-- AetherGuide/Core.lua
local ADDON_NAME, NS = ...

AetherGuide = AetherGuide or {}
local Engine = AetherGuide
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DEFAULTS = {
    autoInteract = true,
    autoPickReward = false,
    autoWaypoint = true,
    autoSuggestZone = true,
    smartOrder = true,
    smartTravel = true,
    gearAdvisor = true,
    soundEnabled = true,
    compact = false,
    showStepList = false,
    locked = false,
    hidden = false,
    minimapAngle = 220,
    showMinimap = true,
    importedGuides = {},
    recordedGuides = {},
    point = { "TOPLEFT", "UIParent", "TOPLEFT", 40, -180 },
    -- The Gold trim theme (GlassThemes.lua) is the look from 3.1. Its tint
    -- and theme key are set for new players below (not here, so they aren't
    -- copied over an older player's own colors).
    glass = {
        bgAlpha = 0.88,
        scale = 1.0,
        borderColor = { 0.66, 0.52, 0.17, 1.0 },
        profileName = "Full Quest HUD",
    },
}

-- 3.2's new look: players still on the old default (never picked a theme or
-- color) get Gold trim once; anyone who chose their own look keeps it.
local function MigrateLook(db)
    if (db.lookVersion or 0) >= 2 then return end
    db.lookVersion = 2
    -- Room for the "what's next" chips.
    if type(db.size) == "table" and tonumber(db.size.h) and db.size.h < 200 then db.size.h = 200 end
    local g = db.glass
    if type(g) ~= "table" or g.themeKey or g.bgColor then return end
    local b = g.borderColor
    local oldDefault = type(b) == "table" and math.abs((b[1] or 0) - 0.45) < 0.01 and math.abs((b[2] or 0) - 0.82) < 0.01
        and math.abs((b[3] or 0) - 1.0) < 0.01 and math.abs((g.bgAlpha or 0.66) - 0.66) < 0.01
    if b == nil or oldDefault then
        g.bgAlpha, g.bgColor, g.borderColor, g.themeKey = 0.88, { 0.04, 0.035, 0.03 }, { 0.66, 0.52, 0.17, 1.0 }, "goldtrim"
    end
end
AetherGuide.MigrateLook = MigrateLook

local CHAR_DEFAULTS = {
    activeGuideId = nil,
    stepIndex = 1,
    guideProgress = {},
    skippedSteps = {},
    dismissedZonePrompts = {},
}

local function CopyDefaults(src, dst)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

-- 8959 is the step-done chime, 888 the guide-done fanfare; Sounds.lua lets
-- the player pick others (Engine.PickSound maps the default to the choice).
local function emitChime(soundId)
    if AetherGuideDB and AetherGuideDB.soundEnabled and PlaySound then
        if Engine.InCutscene and Engine:InCutscene() then return end -- Cutscenes.lua
        soundId = soundId or 8959
        if Engine.PickSound then soundId = Engine.PickSound(soundId) end
        if soundId then pcall(PlaySound, soundId) end
    end
end
local function PlayStepChime(soundId)
    if Engine.disabledFeatures.stepChime then return end
    local ok,err=pcall(emitChime,soundId)
    if not ok then pcall(Engine.FeatureFailed,Engine,"stepChime",err) end
end
Engine.PlayStepChime = PlayStepChime

function Engine:GetActiveGuide()
    local cdb = AetherGuideCharDB
    if not cdb or not cdb.activeGuideId or self.reviewGuide==cdb.activeGuideId then return nil end
    return self:GetGuide(cdb.activeGuideId)
end

function Engine:GetActiveStep()
    local guide = self:GetActiveGuide()
    if not guide then return nil, nil, nil end
    local idx = AetherGuideCharDB.stepIndex or 1
    local step = guide.steps[idx]
    if step and self.SkipChain then
        local ok, virtual = pcall(self.SkipChain.FindLevelStop, self.SkipChain, guide, idx)
        if ok and virtual then step = virtual end
    end
    if step and self.Walkthrough and self.Walkthrough:IsHeld(guide) then
        step = self.Walkthrough:ClearStep(guide) or step
    end
    return step, idx, guide
end

-- An item's name, or "item #1234" until the client has it loaded.
function Engine:ItemName(id)
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if not name and GetItemInfo then name = GetItemInfo(id) end
    return name or L["item #%s"]:format(tostring(id))
end

function Engine:GetStepUtilityInfo(step)
    if not step then return nil end
    local noteLower = (step.note or ""):lower()

    if (step.action == "BUY" or step.action == "ACQUIRE") and step.itemId then
        local itemName = step.itemName
        if not itemName and C_Item and C_Item.GetItemNameByID then
            itemName = C_Item.GetItemNameByID(step.itemId)
        end
        return {
            kind = "BUY",
            label = (step.action=="ACQUIRE" and "Acquire %dx %s" or L["Buy %dx %s"]):format(tonumber(step.count) or 1, itemName or L["item #%s"]:format(tostring(step.itemId))),
            itemId = step.itemId,
        }
    end

    if (step.action=="HANDIN" or step.action=="GATHER" or step.action=="CRAFT") and step.itemId then
        return {kind="MATERIAL",label=(step.action=="HANDIN" and L["Hand in %d × %s"] or L["Gather or craft %d × %s"]):format(step.count or 1,self:ItemName(step.itemId)),itemId=step.itemId}
    end
    if step.itemId or step.useItem then
        local itemName = step.itemName
        if not itemName and step.itemId and C_Item and C_Item.GetItemNameByID then
            itemName = C_Item.GetItemNameByID(step.itemId)
        end
        return {
            kind = "ITEM",
            label = itemName and L["Use item: %s"]:format(itemName) or L["Use quest item"],
            itemId = step.itemId,
        }
    end

    if step.hearth or step.action == "HEARTH" or noteLower:find("hearthstone", 1, true) then
        if step.hearth == "SET" or noteLower:find("set your hearthstone", 1, true) or noteLower:find("bind", 1, true) then
            return { kind = "HEARTH_SET", label = L["Bind your Hearthstone"] }
        end
        return { kind = "HEARTH_USE", label = L["Use Hearthstone"] }
    end

    if step.optional then
        return { kind = "OPTIONAL", label = L["Optional step"] }
    end

    return nil
end

function Engine:GetGuideProgressPercent(guide)
    guide = guide or self:GetActiveGuide()
    if not guide or not guide.steps or #guide.steps == 0 then return 0 end
    local idx = (AetherGuideCharDB and AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress[guide.id])
        or ((AetherGuideCharDB and AetherGuideCharDB.activeGuideId == guide.id and AetherGuideCharDB.stepIndex) or 1)
    local completed, total = self:GetApplicableProgress(guide, idx)
    return total > 0 and math.floor(completed / total * 100 + 0.5) or 0
end

-- Where a step points. A step marked gameWaypoint (used where the route's
-- data doesn't know exactly where an objective or turn-in is, e.g. the new
-- Forever zones) asks the game for the quest's next waypoint first and falls
-- back to its own coordinates. Returns uiMapID, x, y (0-1) or nil.
local function ValidStepPoint(map, x, y)
    return type(map) == "number" and map > 0 and map < math.huge and map % 1 == 0
        and type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1
end
function Engine:GetStepPoint(step)
    if type(step) ~= "table" then return nil end
    if self.CampaignRecovery and AetherGuideCharDB and AetherGuideCharDB.campaignRepair then
        local recovering,map,x,y=self.CampaignRecovery:Point(step)
        if recovering then return map,x,y end
    end
    if (step.questId==5624 or step.questId==5621 or step.questId==5625) and self.ClassProgression and self.ClassProgression:Requirement(step) then return nil end
    if step.gameWaypoint and self.CampaignNavigation then
        local managed,m,x,y=self.CampaignNavigation:LivePoint(step)
        if managed then return m,x,y end
    end
    if step.gameWaypoint and step.questId and C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, mapId, x, y = pcall(C_QuestLog.GetNextWaypoint, step.questId)
        if ok then
            if self.Plain then mapId, x, y = self.Plain(mapId), self.Plain(x), self.Plain(y) end
            if ValidStepPoint(mapId, x, y) and (x ~= 0 or y ~= 0) then return mapId, x, y end
        end
    end
    local mapId, x, y = tonumber(step.zoneMapId), tonumber(step.x), tonumber(step.y)
    if not (mapId and x and y) then return nil end
    local unit = step.coordUnit or "percent"
    if unit == "percent" then x, y = x / 100, y / 100
    elseif unit ~= "normalized" then return nil end
    if ValidStepPoint(mapId, x, y) and (x ~= 0 or y ~= 0) then return mapId, x, y end
    return nil
end

-- Never clear a user replacement. Treat inaccessible waypoint data as unknown.
function Engine:ClearOwnedWaypoint()
    local own = self.lastNativeWaypoint
    if not own or not C_Map or not C_Map.GetUserWaypoint or not C_Map.ClearUserWaypoint then return false end
    local ok, matches = pcall(function()
        local active = C_Map.GetUserWaypoint()
        if not active or not active.position then return false end
        local x, y = active.position.x, active.position.y
        return active.uiMapID == own.map and ValidStepPoint(own.map,x,y)
            and math.abs(x-own.x) < .000001 and math.abs(y-own.y) < .000001
    end)
    if not ok then return false end
    if matches then
        local cleared, result = pcall(C_Map.ClearUserWaypoint)
        if not cleared or result == false then return false end
    end
    self.lastNativeWaypoint = nil
    return matches == true
end

local function placeWaypoint(self,step,force)
    if self.CampaignNavigation and self.CampaignNavigation:Hold(step) then
        self:ClearOwnedWaypoint()
        return
    end
    if not self.CampaignNavigation and step and step.questId and self.CampaignIntelligence and not (AetherGuideCharDB and AetherGuideCharDB.campaignRepair) then
        local g=self:GetActiveGuide()
        local i=AetherGuideCharDB and AetherGuideCharDB.stepIndex
        if g and g.steps[i]==step and self.CampaignIntelligence:Managed(g) and self.CampaignIntelligence:Block(g,i) then
            self:ClearOwnedWaypoint()
            return
        end
    end
    if (self.IsHardcoreProfile and self:IsHardcoreProfile())
        or (not force and AetherGuideDB and AetherGuideDB.autoWaypoint == false) then
        self:ClearOwnedWaypoint()
        return
    end
    if not force and self.CampaignNavigation and self.CampaignNavigation:PreservePin(step) then return end
    local mapId, nx, ny = self:GetStepPoint(step)
    if not mapId or not C_Map or not C_Map.CanSetUserWaypointOnMap or not C_Map.SetUserWaypoint
        or not UiMapPoint or not UiMapPoint.CreateFromCoordinates then
        self:ClearOwnedWaypoint()
        return
    end
    local ok, placed = pcall(function()
        if not C_Map.CanSetUserWaypointOnMap(mapId) then return false end
        local point = UiMapPoint.CreateFromCoordinates(mapId,nx,ny)
        return point and C_Map.SetUserWaypoint(point) ~= false
    end)
    if not ok or not placed then self:ClearOwnedWaypoint(); return end
    self.lastNativeWaypoint={map=mapId,x=nx,y=ny}
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint,true)
    end
end

-- The guide position is committed before navigation. An unavailable map
-- provider must not prevent publication of that committed objective.
function Engine:SetWaypoint(step,force)
    if self.saveBlocked or (self.FoundationRecovery and self.FoundationRecovery.closed) then return end
    local ok,why=pcall(placeWaypoint,self,step,force)
    if not ok then
        pcall(self.ClearOwnedWaypoint,self)
        pcall(self.FeatureFailed,self,"essential:waypoint",why,"waypoint")
    end
end

Engine.LOGIN_QUIET_SECONDS = 0.3
Engine.loginQuiet = false          -- note lines held back at login
Engine.loginQuietHint = false      -- the terrain route hint held back at login
local function Redraw()
    if Engine.MarkNoteLinesDirty then Engine.MarkNoteLinesDirty() end
    if Engine.RedrawTracker then Engine.RedrawTracker() end
end
-- One step a frame: the route hint (terrain), then each reference data pack the
-- note lines use, then whatever features asked to wait (AfterLoginQuiet), then
-- the note lines themselves.
local waiting = {}
function Engine:AfterLoginQuiet(fn)
    if self.loginQuiet then waiting[#waiting + 1] = fn else fn() end
end
function Engine:FinishLoginQuiet()
    local R = self.ReferenceWorld
    local steps = { function() self.loginQuietHint = false; if self.RefreshNavigationContext then self:RefreshNavigationContext() end; Redraw() end }
    -- Each pack is a module: compiled a chunk a frame (StageModule, 9042),
    -- then run; a step answers "again" until its module is in.
    local function staged(name)
        local m = self.GetModule and self:GetModule(name)
        if not (m and self.StageModule) then return nil end
        local finished = self:StageModule(name)
        return not finished and "again" or nil
    end
    for _, pack in ipairs({ "AetherGuide_Risk", "AetherGuide_Guidance", "AetherGuide_Rewards" }) do
        steps[#steps + 1] = function()
            if staged(pack) then return "again" end
            if R and R.Load then pcall(R.Load, R, pack) end
        end
    end
    steps[#steps + 1] = function()                                     -- loads the quest names
        if staged("AetherGuide_QuestNames") then return "again" end
        if self.QuestLevel then pcall(self.QuestLevel, self, 1) end
    end
    local n, released = 0, false
    local function release()
        released = true
        self.loginQuiet = false
        local list = waiting; waiting = {}
        for _, fn in ipairs(list) do pcall(fn) end
        Redraw()
        if self.Startup then self.Startup:Mark("optional") end
    end
    local queued = self.AddJob and self:AddJob("loginQuiet", function()
        n = n + 1
        if steps[n] then
            if steps[n]() == "again" then n = n - 1 end
        elseif waiting[1] then pcall(table.remove(waiting, 1))
        else release() end
        return released
    end, { owner = "Core",noCombat=true,oncePerFrame=true })
    if not queued then
        for _, f in ipairs(steps) do f() end
        self.loginQuietHint = false
        release()
    end
end
function Engine:LoadDemandModules()
    if not C_AddOns or not C_AddOns.GetNumAddOns or not C_AddOns.GetAddOnMetadata or not C_AddOns.LoadAddOn then
        return
    end

    local numAddOns = C_AddOns.GetNumAddOns()
    for i = 1, numAddOns do
        local name, _, _, loadable, reason = C_AddOns.GetAddOnInfo(i)
        local partOf = name and C_AddOns.GetAddOnMetadata(name, "X-Part-Of")
        local isOnDemand = name and C_AddOns.IsAddOnLoadOnDemand and C_AddOns.IsAddOnLoadOnDemand(name)
        if name and partOf == ADDON_NAME and isOnDemand and not loadable and reason == "DEMAND_LOADED"
            and not (self.IsCampaignAddon and self:IsCampaignAddon(name)) and name ~= "AetherGuide_Endgame" and not (self.IsAdaptivePack and self:IsAdaptivePack(name)) then
            pcall(C_AddOns.LoadAddOn, name)
        end
    end
    if self.LoadCampaignAtLogin then self:LoadCampaignAtLogin() end
    if AetherGuideCharDB and AetherGuideCharDB.activeGuideId and self.EnsureGuideLoaded then self:EnsureGuideLoaded(AetherGuideCharDB.activeGuideId) end
end

-- Step filters: a step may carry class, race or faction, each a single value
-- ("WARLOCK") or a list ({ "MAGE", "WARLOCK" }). Class and race use the
-- English file names UnitClass/UnitRace return second (WARRIOR, NightElf...).
local function Same(want, value)
    if want == value then return true end
    -- WoW: Forever's own races (Skyborne) may come back as "Skyborne",
    -- "SkyborneAlliance" or in capitals: a race token matches any race file
    -- that starts with it, ignoring case.
    return type(want) == "string" and type(value) == "string" and #want >= 4
        and value:lower():sub(1, #want) == want:lower()
end

local function MatchesFilter(filter, value)
    if filter == nil then return true end
    if type(filter) == "table" then
        for _, v in ipairs(filter) do
            if Same(v, value) then return true end
        end
        return false
    end
    return Same(filter, value)
end

-- Who you are, read once per frame: the step filter runs for many steps in
-- one pass. GetTime() is the same all through a frame; without it (tests)
-- every call asks again.
local who = {}
local function PlayerIdentity()
    local now = GetTime and GetTime()
    if now == nil or who.at ~= now then
        who.class = UnitClass and select(2, UnitClass("player"))
        who.race = UnitRace and select(2, UnitRace("player"))
        who.faction = UnitFactionGroup and UnitFactionGroup("player")
        who.at = now
    end
    return who.class, who.race, who.faction
end

function Engine:IsStepApplicable(step, proposedGuide, proposedPicks)
    if type(step) ~= "table" then return false end
    -- Look-ahead visits many unrestricted steps. Only identity filters
    -- require a player lookup. Always re-evaluate dynamic gates below.
    if step.class ~= nil or step.race ~= nil or step.faction ~= nil then
        local classFile, raceFile, faction = PlayerIdentity()
        if not (MatchesFilter(step.class, classFile)
            and MatchesFilter(step.race, raceFile)
            and MatchesFilter(step.faction, faction)) then
            return false
        end
    end
    if step.questId and self.CampaignEligibility and not self.CampaignEligibility:Allows(step) then return false end
    -- Class trainer visits, when they're turned off (TrainerVisits.lua).
    if step.action == "TRAIN" and self.TrainerVisits and self.TrainerVisits.Hidden(step) then return false end
    -- Conditions added by features (professions, route choices, reputation...).
    for field, check in pairs(self.stepConditions or {}) do
        if step[field] ~= nil then
            local ok, applies
            if field=="choice" and proposedGuide and type(proposedPicks)=="table" and self.Branches then
                ok,applies=pcall(self.Branches.ChoiceApplies,self.Branches,step.choice,proposedGuide,proposedPicks)
            else
                ok,applies=pcall(check,step[field],step)
            end
            if ok and applies == false then return false end
        end
    end
    return true
end

-- First step at or after idx (dir = 1) or at or before it (dir = -1) that
-- applies to this character, or nil if there is none.
function Engine:FindApplicableStep(guide, idx, dir)
    while idx >= 1 and idx <= #guide.steps do
        if self:IsStepApplicable(guide.steps[idx]) then return idx end
        idx = idx + dir
    end
    return nil
end

function Engine:CampaignEntryTarget(guide)
    local target = guide and tonumber(guide.minLevel)
    if not target or not UnitLevel then return end
    local level = UnitLevel("player")
    if self.Plain then level = self.Plain(level) end
    if type(level) == "number" and level > 0 then
        level = math.max(level, self.knownLevel or 0)
        if level < target then return target, level end
    end
end

-- Read the pending handoff without loading content or changing progress.
function Engine:CampaignHandoff(guide)
    local db = AetherGuideCharDB
    if not db or not guide or db.activeGuideId ~= guide.id
        or db.stepIndex ~= #guide.steps + 1 then return end
    local id = guide.nextGuideId
    if not id and guide.campaignLevelGoal then
        local target, level = self:CampaignEntryTarget({ minLevel = guide.campaignLevelGoal })
        if target then return { title = L["Level cap"], target = target, level = level, terminal = true } end
    end
    local seen = { [guide.id] = true }
    while type(id) == "string" and id ~= "" and not seen[id] do
        seen[id] = true
        local loaded = self:GetGuide(id)
        local saved = db.guideProgress and db.guideProgress[id]
        if not loaded or type(saved) ~= "number" or saved <= #loaded.steps then
            local destination = loaded or (self.CampaignDestination and self:CampaignDestination(id))
            local target, level = self:CampaignEntryTarget(destination)
            return { id = id, title = destination and destination.title or id, target = target, level = level }
        end
        id = loaded.nextGuideId
    end
end

function Engine:SelectGuide(guideId, stepIndex, chaining, returnAnchor, manualJump)
    if self:RunOwnsReturn() then return false,"run" end
    if self.FoundationRecovery and self.FoundationRecovery.closed then return false,"closed" end
    if self.publishingStep then return self:DeferTransition("SelectGuide", guideId, stepIndex, chaining, returnAnchor, manualJump) end
    if self.saveBlocked then return false, "save" end
    local repair=AetherGuideCharDB and AetherGuideCharDB.campaignRepair
    if repair and (guideId~=repair.guide or (stepIndex and stepIndex~=repair.step)) then return false,"recovery" end
    if self.reviewGuide and self.reviewGuide==guideId and (chaining or not stepIndex) then return false,"review" end
    if not self:GetGuide(guideId) and self.EnsureGuideLoaded then self:EnsureGuideLoaded(guideId) end
    local guide = self:GetGuide(guideId)
    if not guide or (guide.experimental and not self:GetSetting("experimentalRoutes")) then return false end

    if guide.experimental and UnitFactionGroup and guide.faction~="Both" and guide.faction~=UnitFactionGroup("player") then return false end
    local moving=not chaining and not returnAnchor and type(stepIndex)=="number"
        and self:CanMoveInChapter(guide,stepIndex)
    if not moving then self:ReconcileRouteLayout(guide) end
    if not chaining and self.Repeatable and guide.repeatable and not stepIndex and self.Repeatable.restarting ~= guideId and self.Repeatable:IsFinished(guide) then
        return self:StartGuideOver(guideId)
    end
    local savedIdx = AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress[guideId]
    local targetIdx = stepIndex or savedIdx or 1
    targetIdx = math.max(1, math.min(math.floor(tonumber(targetIdx) or 1), #guide.steps + 1))
    local requestedIdx = targetIdx
    targetIdx = self:FindApplicableStep(guide, targetIdx, 1) or (#guide.steps + 1)

    if moving and targetIdx~=requestedIdx then self:ReconcileRouteLayout(guide) end

    -- A completed or inapplicable chapter must not become an empty tracker.
    if chaining and targetIdx > #guide.steps then return false, "exhausted" end
    local minLevel = chaining and self:CampaignEntryTarget(guide)
    if minLevel then return false, "level", minLevel end

    if targetIdx <= #guide.steps and self.QuestXP and self.QuestXP.RecordCampaignEntry then
        self.QuestXP:RecordCampaignEntry(guide, requestedIdx)
    end
    self.reviewGuide = nil
    if manualJump and AetherGuideCharDB.activeGuideId==guideId and targetIdx>AetherGuideCharDB.stepIndex then
        self:FireEvent("CAMPAIGN_MANUAL",guide,AetherGuideCharDB.stepIndex,"jump",targetIdx)
    end
    AetherGuideCharDB.activeGuideId = guideId
    AetherGuideCharDB.stepIndex = targetIdx
    AetherGuideCharDB.guideProgress[guideId] = returnAnchor and guide.steps[returnAnchor] and math.min(returnAnchor,targetIdx) or targetIdx
    -- Picking a step by hand keeps it in focus until it's done or you move on.
    self.holdFocus = stepIndex ~= nil
    self.pickedStep = stepIndex and targetIdx or nil
    if stepIndex and self.Walkthrough then self.Walkthrough:Release(guide) end
    self:RefreshPassedPoint(guide)

    local step = self:GetActiveStep()
    self:SetWaypoint(step)
    self:FireEvent("STEP_CHANGED", guide, step, targetIdx)
    if not self.holdFocus and targetIdx <= #guide.steps then self:EvaluateProgress() end
    return true
end

function Engine:JumpToStep(stepIndex)
    if self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false,"recovery" end
    if self.publishingStep then return self:DeferTransition("JumpToStep", stepIndex) end
    local guide = self:GetActiveGuide()
    stepIndex = tonumber(stepIndex)
    if not guide or not stepIndex then return false end
    stepIndex = math.max(1, math.min(math.floor(stepIndex), #guide.steps))
    -- Picking a skipped step from the list brings it back.
    local skipped = AetherGuideCharDB.skippedSteps and AetherGuideCharDB.skippedSteps[guide.id]
    if skipped then skipped[stepIndex] = nil end
    return self:SelectGuide(guide.id, stepIndex, false, nil, true)
end

function Engine:PreviousStep()
    if self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false,"recovery" end
    if self.publishingStep then return self:DeferTransition("PreviousStep") end
    local _, currentIdx, activeGuide = self:GetActiveStep()
    if not activeGuide then return end

    local prevIdx = self:FindApplicableStep(activeGuide, math.min((currentIdx or 1) - 1, #activeGuide.steps), -1)
    if not prevIdx then return end
    AetherGuideCharDB.stepIndex = prevIdx
    AetherGuideCharDB.guideProgress[activeGuide.id] = prevIdx
    local prevStep = activeGuide.steps[prevIdx]
    local skipped = AetherGuideCharDB.skippedSteps and AetherGuideCharDB.skippedSteps[activeGuide.id]
    if skipped and skipped[prevIdx] then skipped[prevIdx] = nil end -- going back to a skipped step un-skips it
    self.holdFocus, self.pickedStep = true, prevIdx
    if self.Walkthrough then self.Walkthrough:Release(activeGuide) end
    self:SetWaypoint(prevStep)
    self:FireEvent("STEP_CHANGED", activeGuide, prevStep, prevIdx)
end

function Engine:SkipStep(review)
    if self:RunOwnsReturn() then return false,"run" end
    if self.publishingStep then return self:DeferTransition("SkipStep") end
    local step, currentIdx, activeGuide = self:GetActiveStep()
    if not activeGuide or not step then return end
    if self.CampaignRouteReview and self.CampaignRouteReview:Handles(activeGuide) and not review then
        return self.CampaignRouteReview:Show(self.CampaignRouteReview:Skip(activeGuide))
    end
    if step.walkthroughClear then -- done with the dungeon: the walkthrough finishes
        self.Walkthrough:Release(activeGuide)
        return self:FinishGuide(activeGuide)
    end
    local handled, plan
    if self.SkipChain then handled, plan = self.SkipChain:BeforeSkip(step, currentIdx, activeGuide) end
    if handled then return end

    AetherGuideCharDB.skippedSteps = AetherGuideCharDB.skippedSteps or {}
    AetherGuideCharDB.skippedSteps[activeGuide.id] = AetherGuideCharDB.skippedSteps[activeGuide.id] or {}
    AetherGuideCharDB.skippedSteps[activeGuide.id][currentIdx] = true
    self.lastSkipped = { guide = activeGuide.id, idx = currentIdx }
    self:FireEvent("CAMPAIGN_MANUAL",activeGuide,currentIdx,"skip",nil,plan and plan.steps)

    if review and review.kind=="skip" then
        if review.target then self:SelectGuide(activeGuide.id,review.target)
        else self:FinishGuide(activeGuide) end
    elseif self:IsSmartOrderOn() then
        self.holdFocus = false
        self:EvaluateProgress()
    else
        self:AdvanceStep()
    end
    if self.SkipChain then self.SkipChain:AfterSkip(activeGuide, currentIdx, plan) end
end

-- Bring back a skipped step and put it in focus: the given one, or the last skipped.
function Engine:UnskipStep(guideId, stepIdx)
    if self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false,"recovery" end
    if self.publishingStep then return self:DeferTransition("UnskipStep", guideId, stepIdx) end
    if not guideId and self.lastSkipped then
        guideId, stepIdx = self.lastSkipped.guide, self.lastSkipped.idx
    end
    if self.SkipChain then self.SkipChain:BeforeUnskip(guideId, stepIdx) end
    local list = AetherGuideCharDB and AetherGuideCharDB.skippedSteps and AetherGuideCharDB.skippedSteps[guideId or ""]
    if not list or not stepIdx or not list[stepIdx] then return false end
    list[stepIdx] = nil
    self.lastSkipped = nil
    local active = self:GetActiveGuide()
    if active and active.id == guideId then
        AetherGuideCharDB.stepIndex = stepIdx
        AetherGuideCharDB.guideProgress[guideId] = math.min(AetherGuideCharDB.guideProgress[guideId] or stepIdx, stepIdx)
        self.holdFocus, self.pickedStep = true, stepIdx
        if self.Walkthrough then self.Walkthrough:Release(active) end
        local step = active.steps[stepIdx]
        self:SetWaypoint(step)
        self:FireEvent("STEP_CHANGED", active, step, stepIdx)
    end
    return true
end

function Engine:IsStepSkipped(guideId, stepIdx)
    local db = AetherGuideCharDB
    local skips = db and db.skippedSteps
    local rows = skips and skips[guideId]
    return rows and rows[stepIdx] == true
end

-- The Next button: move on by hand and keep that step in focus.
function Engine:NextStep()
    if self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false,"recovery" end
    if self.publishingStep then return self:DeferTransition("NextStep") end
    self:ConfirmHardcoreAdvance(function()
        local cur,idx,g=self:GetActiveStep();local db=AetherGuideCharDB
        if cur and cur.walkthroughClear then self.Walkthrough:Release(g);return self:FinishGuide(g) end
        local anchor=g and db and db.guideProgress and db.guideProgress[g.id]
        -- An alternate smart focus is not the route anchor. Manual Next must
        -- not silently pass earlier unfinished tasks. Return to the anchor;
        -- explicit Skip remains a separate user action.
        if anchor and idx and idx>anchor and not self.holdFocus and g.steps[anchor] then
            db.stepIndex=anchor;self.holdFocus=true
            if self.GuideOptimization then self.GuideOptimization.active=nil end
            self:SetWaypoint(g.steps[anchor]);self:FireEvent("STEP_CHANGED",g,g.steps[anchor],anchor)
            return
        end
        if cur and g then self:FireEvent("CAMPAIGN_MANUAL",g,idx,cur.virtual and "level" or "next") end
        self.holdFocus=true; self:AdvanceStep()
    end)
end

function Engine:AdvanceStep()
    if self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false,"recovery" end
    if self.publishingStep then return self:DeferTransition("AdvanceStep") end
    local _, currentIdx, activeGuide = self:GetActiveStep()
    if not activeGuide then return end
    currentIdx = currentIdx or 0

    local nextIdx = self:FindApplicableStep(activeGuide, currentIdx + 1, 1)
    local trip=self.ClassProgression and self.ClassProgression:Trip()
    if trip and activeGuide.id==trip.destination and
        (not nextIdx or activeGuide.steps[nextIdx].questId~=trip.quest or self.ClassProgression:Finished()) then
        self:ClearOwnedWaypoint()
        return false
    end
    if nextIdx then
        AetherGuideCharDB.stepIndex = nextIdx
        AetherGuideCharDB.guideProgress[activeGuide.id] = nextIdx
        local nextStep = activeGuide.steps[nextIdx]
        self:SetWaypoint(nextStep)
        PlayStepChime(8959)
        self:FireEvent("STEP_CHANGED", activeGuide, nextStep, nextIdx)
        return
    end
    -- A dungeon walkthrough out of steps while you're still inside with bosses
    -- left stays on, showing the bosses (Walkthrough.lua), instead of finishing.
    if self.Walkthrough and self.Walkthrough:Hold(activeGuide) then return end
    self:FinishGuide(activeGuide)
end

-- The guide is done: on to the next one, or finished.
function Engine:FinishGuide(activeGuide)
    if self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false end
    if self.publishingStep then return self:DeferTransition("FinishGuide",activeGuide) end
    local db = AetherGuideCharDB
    if not db or not activeGuide or db.activeGuideId ~= activeGuide.id then return false end
    local finish = #activeGuide.steps + 1
    if db.stepIndex == finish and db.guideProgress[activeGuide.id] == finish then return false end
    db.guideProgress[activeGuide.id], db.stepIndex = finish, finish
    PlayStepChime(888)
    if self.QuestXP and self.QuestXP.RecordCampaignFinish then self.QuestXP:RecordCampaignFinish(activeGuide) end

    self:FireEvent("CAMPAIGN_EXIT",activeGuide)
    local resumed, id, minLevel, state = self:ResumeCampaign(activeGuide)
    if resumed then return true end
    self:ClearOwnedWaypoint()
    self:FireEvent("GUIDE_COMPLETED", activeGuide)
    if state=="loading" then return true end
    if minLevel then
        self:Print(L["The next chapter starts at level %d. When ready, use /ag campaign resume."]:format(minLevel))
    elseif id and id ~= "" then
        self:Print(L["Campaign stopped. Check the next guide: %s"]:format(tostring(id)))
    end
    return true
end

-- Retry an interrupted handoff from a completed chapter without replaying it.
function Engine:ResumeCampaign(activeGuide)
    activeGuide = activeGuide or self:GetActiveGuide()
    local db = AetherGuideCharDB
    if not db or not activeGuide or db.activeGuideId ~= activeGuide.id
        or db.stepIndex ~= #activeGuide.steps + 1 then return false end
    if self.CampaignJourney and self.CampaignJourney:Managed(activeGuide) and activeGuide.nextGuideId then
        return self.CampaignJourney:Continue(activeGuide)
    end
    -- SelectGuide reconciles changed layouts before reading saved progress.
    -- Preserve alternate branch positions. Only an explicit restart clears them.
    local seen = { [activeGuide.id] = true }
    local id = activeGuide.nextGuideId
    while type(id) == "string" and id ~= "" do
        if seen[id] then break end
        seen[id] = true
        local selected, reason, minLevel = self:SelectGuide(id, nil, true)
        if reason == "level" then return false, id, minLevel end
        if selected then return true end
        if reason ~= "exhausted" then break end
        local guide = self:GetGuide(id)
        id = guide and guide.nextGuideId
    end
    return false, id
end

-- Steps finished by something that happened (trainer closed, flight path
-- learned, hearthstone bound or used) are flagged here, keyed by guide and
-- step, so the flag only counts for the step that was active at the time.
local stepFlags = {}
-- Forget the flags of one guide's steps (when the guide is started over).
function Engine:ClearStepFlags(guideId)
    local prefix = tostring(guideId) .. ":"
    for k in pairs(stepFlags) do
        if k:sub(1, #prefix) == prefix then stepFlags[k] = nil end
    end
end

local function StepKey(guide, idx)
    return tostring(guide and guide.id) .. ":" .. tostring(idx)
end

local function FlagActiveStep(action, matches)
    local step, idx, guide = Engine:GetActiveStep()
    if step and step.action == action and (not matches or matches(step)) then
        stepFlags[StepKey(guide, idx)] = true
        Engine:EvaluateProgress()
    end
end

local function GetItemCountSafe(itemId)
    if C_Item and C_Item.GetItemCount then
        return C_Item.GetItemCount(itemId) or 0
    end
    return GetItemCount and GetItemCount(itemId) or 0
end

-- Distance in yards from the player to a step's coordinates, or nil when
-- either position is unknown or they are on different continents.
-- Where you are in world yards (continent, x, y), read once per frame:
-- closest task first measures many steps in one pass.
local here = {}
function Engine:InvalidatePlayerWorldPosition() here.at = nil end

function Engine:GetPlayerWorldPos()
    local now = GetTime and GetTime()
    if now ~= nil and here.at == now then return here.cont, here.x, here.y end
    here.at, here.cont, here.x, here.y = now, nil, nil, nil
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetWorldPosFromMapPos then return nil end
    local playerMap = C_Map.GetBestMapForUnit("player")
    local playerPos = playerMap and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(playerMap, "player")
    if not playerPos then return nil end
    local cont, world = C_Map.GetWorldPosFromMapPos(playerMap, playerPos)
    if not world then return nil end
    local P = AetherGuide.Plain
    if P(world.x) == nil or P(world.y) == nil then return nil end -- hidden here (some instances)
    here.cont, here.x, here.y = cont, world.x, world.y
    return cont, world.x, world.y
end

-- Where a step is in world yards. A step's spot doesn't move, so it's
-- worked out once (again only if the step points somewhere else, as
-- steps that ask the game for the quest's waypoint can).
local stepWorld = setmetatable({}, { __mode = "k" })
function Engine:GetStepWorldPos(step)
    local mapId, nx, ny = self:GetStepPoint(step)
    if not mapId or not C_Map or not C_Map.GetWorldPosFromMapPos then return nil end
    local c = stepWorld[step]
    if c and c.map == mapId and c.nx == nx and c.ny == ny then return c.cont, c.x, c.y end
    local cont, world = C_Map.GetWorldPosFromMapPos(mapId, CreateVector2D and CreateVector2D(nx, ny) or { x = nx, y = ny })
    if not world then return nil end
    stepWorld[step] = { map = mapId, nx = nx, ny = ny, cont = cont, x = world.x, y = world.y }
    return cont, world.x, world.y
end

local function distanceToStep(self,step)
    local tCont, tx, ty = self:GetStepWorldPos(step)
    if not tx then return nil end
    local pCont, px, py = self:GetPlayerWorldPos()
    if not px or pCont ~= tCont then return nil end
    local dx, dy = tx - px, ty - py
    return math.sqrt(dx * dx + dy * dy)
end

function Engine:GetDistanceToStep(step)
    -- Smart ordering can still use the authored order without a map position.
    local ok,d=pcall(distanceToStep,self,step)
    if ok then return d end
    return nil
end

-- Where a step is, compared with where you are: the step's zone and continent
-- names, and whether you're already in that zone or on that continent.
local ZONE_TYPE, CONTINENT_TYPE = 3, 2 -- Enum.UIMapType.Zone, .Continent
local mapInfoCache = {}
local function MapInfo(mapId)
    if not mapId or not C_Map or not C_Map.GetMapInfo then return nil end
    local info = mapInfoCache[mapId]
    if info == nil then
        info = C_Map.GetMapInfo(mapId) or false
        AetherGuide.BoundedSet(mapInfoCache, mapId, info, 512)
    end
    return info or nil
end

-- Walk up the map tree to the first map of the given type (or the last one found).
local function Ancestor(mapId, wantType)
    local id, guard = mapId, 0
    while id and guard < 12 do
        guard = guard + 1
        local info = MapInfo(id)
        if not info then return nil end
        if (info.mapType or 99) <= wantType then return id, info end
        id = info.parentMapID
        if id == 0 then return nil end
    end
    return nil
end

function Engine:GetStepWhere(step)
    local ok,mapId=pcall(self.GetStepPoint,self,step)
    if not ok or not mapId then return nil end
    local zoneId, zoneInfo = Ancestor(mapId, ZONE_TYPE)
    local contId, contInfo = Ancestor(mapId, CONTINENT_TYPE)
    local where = {
        mapId = mapId,
        zone = (zoneInfo and zoneInfo.name) or (MapInfo(mapId) or {}).name,
        continent = contInfo and contInfo.name,
        sameZone = false,
        sameContinent = false,
    }
    local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if playerMap then
        local pZone = Ancestor(playerMap, ZONE_TYPE)
        local pCont = Ancestor(playerMap, CONTINENT_TYPE)
        where.sameZone = playerMap == mapId or (pZone ~= nil and pZone == zoneId)
        where.sameContinent = where.sameZone or (pCont ~= nil and pCont == contId)
    else
        where.sameZone, where.sameContinent = true, true -- unknown: don't nag
    end
    return where
end

-- Every quest this character has turned in, read once at login and kept up to
-- date as quests are turned in. Falls back to asking the game one quest at a time.
Engine.completedQuests = {}
function Engine:LoadQuestHistory()
    local done = {}
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        for _, id in ipairs(C_QuestLog.GetAllCompletedQuestIDs() or {}) do done[id] = true end
    elseif GetQuestsCompleted then
        local t = GetQuestsCompleted() or {}
        for id, v in pairs(t) do if v then done[id] = true end end
    end
    self.completedQuests = done
    if self.JourneyState then
        for q in pairs(self.JourneyState.seen) do done[q] = true end
    end
end

local function QuestDoneFor(_, qid)
    if not qid then return false end
    if Engine.completedQuests[qid] then return true end
    local completed = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    return completed and Engine.Plain(completed(qid)) == true or false
end
Engine.IsQuestDone = QuestDoneFor
local function IsQuestDone(qid) return QuestDoneFor(Engine, qid) end

-- The quest objective a COMPLETE step covers. Matched by its English name
-- first; on other languages the name won't match, so fall back to the
-- objective's type and its place among objectives of that type
-- (objectiveType/objectiveSlot, written by the route generator).
function Engine:FindStepObjective(step, objectives)
    if type(step.objective) == "string" then
        local wanted = step.objective:lower()
        for _, obj in ipairs(objectives) do
            if obj.text and obj.text:lower():find(wanted, 1, true) then return obj end
        end
    end
    local kind, slot = step.objectiveType, tonumber(step.objectiveSlot)
    if kind and slot then
        local n = 0
        for _, obj in ipairs(objectives) do
            if obj.type == kind then
                n = n + 1
                if n == slot then return obj end
            end
        end
    end
    return nil
end

local DEFAULT_ARRIVAL_RADIUS = 25

local function IsStepComplete(step, idx, guide)
    if not step then return false end
    local action = step.action
    if step.questId and action=="COMPLETE" and Engine.CampaignRecovery and Engine.CampaignRecovery:Failure(step.questId) then return false end
    if Engine.Adaptive and step.stageTarget and step.skillName then
        local rank=Engine.Adaptive:Skill(step.skillName); if rank and rank>=step.stageTarget then return true end
    end
    if Engine.Adaptive and Engine.Adaptive:IsAction(action) then return Engine.Adaptive:Complete(step, guide, idx) end
    if Engine.Endgame and Engine.Endgame:IsAction(action) then return Engine.Endgame:Complete(step, guide, idx) end

    if action == "GRIND" then
        -- UnitLevel can lag PLAYER_LEVEL_UP by a moment, so use whichever is higher.
        local level = math.max(UnitLevel and UnitLevel("player") or 0, Engine.knownLevel or 0)
        return level >= (tonumber(step.level) or math.huge)
    elseif action == "BUY" then
        return step.itemId ~= nil and GetItemCountSafe(step.itemId) >= (tonumber(step.count) or 1)
    elseif (action == "FLY" or action == "HEARTH") and step.arrivalMapId then
        if UnitOnTaxi and Engine.Plain(UnitOnTaxi("player")) then return false end
        local currentMap = C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player"))
        if currentMap ~= step.arrivalMapId then return false end
        if action == "HEARTH" then
            local distance = Engine:GetDistanceToStep(step)
            return distance ~= nil and distance <= 150
        end
        return true
    elseif action == "TRAIN" or action == "FLY" or action == "HEARTH" then
        return stepFlags[StepKey(guide, idx)] == true
    elseif action == "TRAVEL" then
        if Engine.Walkthrough and Engine.Walkthrough:ReachedEntrance(guide, step, idx) then return true end
        if Engine.GuideQuality then local evidence=Engine.GuideQuality:TravelEvidence(guide,step,idx);if evidence~=nil then return evidence end end
        local dist = Engine:GetDistanceToStep(step)
        -- 9.0 (9134): doors, NPCs and broad areas each have their own radius (Wayfinding.lua).
        local radius = Engine.ArrivalRadius and Engine:ArrivalRadius(step) or tonumber(step.radius) or DEFAULT_ARRIVAL_RADIUS
        return dist ~= nil and dist <= radius
    end

    if not step.questId then return false end
    local qid = step.questId

    if action == "ACCEPT" then
        return IsQuestDone(qid) or (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid)) or false
    elseif action == "COMPLETE" then
        if IsQuestDone(qid) then
            return true
        end
        if not (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid)) then
            return false
        end
        -- objective = "Okra": this step only covers the objective whose text
        -- contains that name, for quests whose objectives are in different places.
        if type(step.objective) == "string" and C_QuestLog.GetQuestObjectives then
            local obj = Engine:FindStepObjective(step, C_QuestLog.GetQuestObjectives(qid) or {})
            if obj and obj.finished then return true end
        end
        if C_QuestLog.ReadyForTurnIn then
            return C_QuestLog.ReadyForTurnIn(qid)
        end
        return C_QuestLog.IsComplete and C_QuestLog.IsComplete(qid) or false
    elseif action == "TURNIN" then
        return IsQuestDone(qid)
    end

    return false
end

-- Which quest reward to take when there is a choice: step.reward (an index),
-- or step.rewardByClass[CLASS] with an optional DEFAULT entry. nil = let the
-- player choose.
function Engine:GetRewardChoice(step, numChoices)
    if not step or not numChoices or numChoices < 2 then return nil end
    local pick = step.reward
    if type(step.rewardByClass) == "table" then
        local classFile = UnitClass and select(2, UnitClass("player"))
        pick = step.rewardByClass[classFile] or step.rewardByClass.DEFAULT or pick
    end
    pick = tonumber(pick)
    if pick and pick >= 1 and pick <= numChoices then
        return pick
    end
    return nil
end

-- Step by step, in route order: move on while the current step is done.
local function EvaluateInOrder(self)
    local advanced = false
    local safety = 0
    self:BackToPickedUpQuest()
    while safety < 50 do
        safety = safety + 1
        local step, idx, guide = self:GetActiveStep()
        if not guide or not step or idx > #guide.steps then
            break
        end
        if step.walkthroughClear then
            if self.Walkthrough:HoldOver(guide) then
                self.Walkthrough:Release(guide)
                self:FinishGuide(guide)
                advanced = true
            end
            break
        end
        if self.Adaptive and self.Adaptive:MaybeLoop(step,guide,idx) then return true end
        local done = not self:IsStepApplicable(step) or self:IsStepSkipped(guide.id, idx) or IsStepComplete(step, idx, guide)
        if not done and not self:IsPickedStep(idx) and self:IsUnheldQuestStep(guide, idx) then
            self:NoteUnheldPassed(guide, idx)
            done = true
        end
        if done then
            if self:AdvanceStep()==false then break end
            advanced = true
        else
            break
        end
    end
    return advanced
end

---------------------------------------------------------------------------
-- Smart order: read the quest log, skip what's already done wherever it is
-- in the route, and point at the closest thing you can do right now.
--
-- The anchor (guideProgress) is the first step that isn't done yet. From
-- there the engine looks ahead through the current stretch of the route, up
-- to SMART_WINDOW steps and stopping at the next travel, flight, hearth,
-- trainer or level-up step, and focuses the nearest step that can be done now:
-- an objective for a quest you have, a turn-in that's ready, or a pickup with
-- no turn-in still waiting before it. The anchor step itself is always an
-- option, so the route never runs away from you.
---------------------------------------------------------------------------
local SMART_WINDOW = 15
local SWITCH_MARGIN = 30 -- yards; stops the focus flipping between two near-equal tasks
local function IsOrderBarrier(action) return action ~= "ACCEPT" and action ~= "COMPLETE" and action ~= "TURNIN" end

-- Smart order is for routes. Side content (professions, events, walkthroughs...)
-- keeps its written order; leveling and unrecognised (imported) guides keep it on.
local ROUTE_PURPOSE = { starter = true, campaign = true, speed = true, alt = true, hardcore = true, group = true, unknown = true }
-- A route you follow (leveling or imported), as opposed to side content. Not the
-- same as "picked for you": imported guides are routes but never auto-selected.
function Engine:IsRouteGuide(guide)
    return type(guide) == "table" and ROUTE_PURPOSE[(self:GuidePurpose(guide))] == true
end
function Engine:IsSmartOrderOn()
    local active=self:GetActiveGuide(); if active and not self:IsRouteGuide(active) then return false end
    if self.IsHardcoreProfile and self:IsHardcoreProfile() then return false end
    return not AetherGuideDB or AetherGuideDB.smartOrder ~= false
end

-- Starting a route part-way through: every step before the last turn-in
-- you've already completed counts as passed, except objectives and turn-ins
-- for quests still in your log.
Engine.passedPoint = {}
function Engine:RefreshPassedPoint(guide)
    if not guide then return end
    if guide.repeatable then self.passedPoint[guide.id]=0; return end
    if self.StartAnywhere then self.passedPoint[guide.id]=self.StartAnywhere:DensePassedPoint(guide); return end
    local point = 0
    for i = #guide.steps, 1, -1 do
        local s = guide.steps[i]
        -- Only turn-ins that are for this character count (another class's or
        -- the other path's quest done by someone else must not move it).
        -- A quest several route paths share counts only where Branches.lua says.
        if s.action == "TURNIN" and s.questId and self:IsStepApplicable(s) and IsQuestDone(s.questId)
            and (not self.CountsForPassedPoint or self:CountsForPassedPoint(guide, s)) then
            point = i
            break
        end
    end
    self.passedPoint[guide.id] = point
end

local function IsOnQuest(qid)
    return qid and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid)
end

local function IsReadyToTurnIn(qid)
    if not IsOnQuest(qid) then return false end
    if C_QuestLog.ReadyForTurnIn then return C_QuestLog.ReadyForTurnIn(qid) end
    return C_QuestLog.IsComplete and C_QuestLog.IsComplete(qid)
end

-- Index of the first ACCEPT step for a quest in a guide (cached per guide).
local acceptIndex = setmetatable({}, { __mode = "k" })
-- The first pickup for a quest that applies to you. A quest can appear in
-- several route choices; steps for a path you didn't pick don't count.
local function FirstAccept(guide, qid)
    local map = acceptIndex[guide]
    if not map then
        map = {}
        for i, st in ipairs(guide.steps) do
            if st.action == "ACCEPT" and st.questId then
                map[st.questId] = map[st.questId] or {}
                table.insert(map[st.questId], i)
            end
        end
        acceptIndex[guide] = map
    end
    for _, i in ipairs(map[qid] or {}) do
        if Engine:IsStepApplicable(guide.steps[i]) then return i end
    end
    return nil
end

-- Can this pickup still be offered to you? Uses the requirements the campaign
-- writes on ACCEPT steps: pre (prerequisite quests) with preNeed (how many of
-- them; 1 = any one), excl (quests that close this one off) and minLevel.
-- Returns "ok", "wait" (a prerequisite is in your log or still ahead in the
-- route, or you're under the level) or "closed" (you can't get it any more).
local turnInIndex = setmetatable({}, { __mode = "k" })
local function TurnInAhead(guide, qid)
    local map = turnInIndex[guide]
    if not map then
        map = {}
        for i, st in ipairs(guide.steps) do
            if st.action == "TURNIN" and st.questId then
                map[st.questId] = map[st.questId] or {}
                table.insert(map[st.questId], i)
            end
        end
        turnInIndex[guide] = map
    end
    for _, i in ipairs(map[qid] or {}) do
        if Engine:IsStepApplicable(guide.steps[i]) and not Engine:IsStepSkipped(guide.id,i) then return i end
    end
    return nil
end

function Engine:QuestAvailability(step, guide)
    if type(step) ~= "table" then return "ok" end
    if step.action ~= "ACCEPT" then return self.IsWaitingForSkill and self:IsWaitingForSkill(step) and "wait" or "ok" end
    if self.CampaignEligibility and guide and self.CampaignJourney:Managed(guide) then
        if step.questId==90865 and guide.faction=="Alliance" and step.zoneMapId==2482
            and step.pre and step.pre[1]==94782 then
            if IsOnQuest(90865) or IsQuestDone(90865) then return "ok" end
            return "wait"
        end
        if self.CampaignEligibility:Review(guide,step) then return "wait" end
    end
    if type(step.excl) == "table" then
        for _, q in ipairs(step.excl) do
            if IsQuestDone(q) or IsOnQuest(q) then return "closed" end
        end
    end
    if type(step.pre) == "table" and #step.pre > 0 then
        local need = tonumber(step.preNeed) or #step.pre
        if need < 0 or need > #step.pre or need % 1 ~= 0 then return "closed" end
        local have, could, seen = 0, 0, {}
        for _, raw in ipairs(step.pre) do
            local q = tonumber(raw)
            if q and q > 0 and q % 1 == 0 and not seen[q] then
                seen[q] = true
                if IsQuestDone(q) then
                    have, could = have + 1, could + 1
                elseif IsOnQuest(q) or (guide and TurnInAhead(guide, q)) then
                    could = could + 1
                end
            end
        end
        if have < need then
            return could >= need and "wait" or "closed"
        end
    end
    if tonumber(step.minLevel) then
        local level = math.max(UnitLevel and UnitLevel("player") or 0, self.knownLevel or 0)
        if level < tonumber(step.minLevel) then return "wait" end
    end
    if self.IsWaitingForSkill and self:IsWaitingForSkill(step) then return "wait" end
    return "ok"
end

local function IsStepDone(self, guide, idx)
    local step = guide.steps[idx]
    if not self:IsStepApplicable(step) then return true end
    if self:IsStepSkipped(guide.id, idx) then return true end
    if IsStepComplete(step, idx, guide) then return true end
    if step.questId and self.CampaignIntelligence and self.CampaignIntelligence:Managed(guide)
        and (step.action=="ACCEPT" or step.action=="COMPLETE" or step.action=="TURNIN") then return false end
    if self.Adaptive and self.Adaptive:IsAction(step.action) then return false end
    if self.Endgame and self.Endgame:IsAction(step.action) then return false end
    local passed = self.passedPoint[guide.id] or 0
    if idx < passed then
        local keep = step.questId and IsOnQuest(step.questId)
            and (step.action == "COMPLETE" or step.action == "TURNIN")
        return not keep
    end
    -- A pickup you can't get any more (its prerequisite was skipped, or another
    -- quest closed it off) is passed, along with its objectives and turn-in below.
    if step.action == "ACCEPT" and self:QuestAvailability(step, guide) == "closed" then
        return true
    end
    -- An objective or turn-in for a quest you don't have can't be done. Pass it
    -- unless the route still has its pickup ahead of you.
    if (step.action == "COMPLETE" or step.action == "TURNIN") and step.questId
        and not IsOnQuest(step.questId)
        and not IsQuestDone(step.questId) then
        local acc = FirstAccept(guide, step.questId)
        if not acc or acc > idx or acc < passed or self:IsStepSkipped(guide.id, acc)
            or self:QuestAvailability(guide.steps[acc], guide) == "closed"
            or (Engine.MovedPast and Engine.MovedPast(self, guide, acc)) then
            return true
        end
        return false
    end
    return false
end
Engine.IsStepDone = IsStepDone

-- Steps that shouldn't hold the route up once you've clearly moved on: travel,
-- flight path, hearth and trainer steps, and anything optional. "Moved on"
-- means you have, or have finished, a quest the route only picks up after it.
local SOFT = { TRAVEL = true, FLY = true, HEARTH = true, TRAIN = true }
local MOVED_ON_LOOKAHEAD = 40
local function MovedPast(self, guide, idx)
    if self.CampaignIntelligence and self.CampaignIntelligence:Managed(guide) then return false end
    local step = guide.steps[idx]
    if self.Endgame and self.Endgame:IsAction(step.action) then return false end
    if self.Adaptive and self.Adaptive:IsAction(step.action) then return false end
    if not (SOFT[step.action] or step.optional) then return false end
    -- A repeatable guide's travel stops are walked again on every lap.
    if guide.repeatable and step.action == "TRAVEL" then return false end
    for k = idx + 1, math.min(#guide.steps, idx + MOVED_ON_LOOKAHEAD) do
        local q = guide.steps[k].questId
        if q and self:IsStepApplicable(guide.steps[k]) and (IsOnQuest(q) or IsQuestDone(q)) then
            local acc = FirstAccept(guide, q)
            if acc and acc > idx then return true end
        end
    end
    return false
end
Engine.MovedPast = MovedPast

-- Side guides (dungeon walkthroughs and the like) keep their written order and
-- list objectives and turn-ins for quests you pick up elsewhere. One for a quest
-- you don't have, haven't done and can't get from this guide before it can't be
-- done, so the guide moves past it instead of waiting there. Routes keep their
-- own rules (IsStepDone, skip chains).
function Engine:IsUnheldQuestStep(guide, idx)
    local trip=self.ClassProgression and self.ClassProgression:Trip()
    if trip and guide and guide.id==trip.destination then return false end
    local step = guide and guide.steps and guide.steps[idx]
    if not step or not step.questId or (step.action ~= "COMPLETE" and step.action ~= "TURNIN") then return false end
    if self:IsRouteGuide(guide) then return false end
    local q = step.questId
    if IsOnQuest(q) or IsQuestDone(q) then return false end
    local acc = FirstAccept(guide, q)
    if not acc or acc > idx then return true end
    return self:IsStepSkipped(guide.id, acc) or self:QuestAvailability(guide.steps[acc], guide) == "closed"
end

-- The step you picked yourself (from the list, Back or Unskip) stays in view
-- even when it's for a quest you don't have. Next doesn't pick the step it lands on.
function Engine:IsPickedStep(idx)
    return self.holdFocus == true and idx ~= nil and self.pickedStep == idx
end

-- Steps passed that way, per guide, so a quest you pick up later (an item that
-- drops inside, a giver you meet on the way) brings its step back.
function Engine:NoteUnheldPassed(guide, idx)
    local cdb = AetherGuideCharDB
    if not cdb then return end
    cdb.unheldPassed = cdb.unheldPassed or {}
    cdb.unheldPassed[guide.id] = cdb.unheldPassed[guide.id] or {}
    cdb.unheldPassed[guide.id][idx] = true
end

-- Back to the first such step whose quest you now have. Not while you hold a
-- step you picked by hand.
function Engine:BackToPickedUpQuest()
    local _, idx, guide = self:GetActiveStep()
    if self:IsPickedStep(idx) then return false end
    local cdb = AetherGuideCharDB
    local passed = guide and idx and cdb and cdb.unheldPassed and cdb.unheldPassed[guide.id]
    if not passed then return false end
    local held = self.Walkthrough and self.Walkthrough:IsHeld(guide)
    local back
    for i in pairs(passed) do
        local s = guide.steps[i]
        if not s then
            passed[i] = nil
        elseif (i < idx or held and i == idx) and s.questId and IsOnQuest(s.questId) and self:IsStepApplicable(s) and not self:IsStepSkipped(guide.id, i)
            and not IsStepComplete(s, i, guide) and (not back or i < back) then
            back = i
        end
    end
    if not back then return false end
    passed[back] = nil
    if held then self.Walkthrough:Release(guide) end
    cdb.stepIndex, cdb.guideProgress[guide.id] = back, back
    self:SetWaypoint(guide.steps[back])
    self:FireEvent("STEP_CHANGED", guide, guide.steps[back], back)
    return true
end

-- The checks above, for features that explain them (Why.lua). Read-only use.
Engine.StepChecks = {
    IsStepComplete = IsStepComplete,
    FirstAccept = FirstAccept,
    IsOnQuest = IsOnQuest,
    IsQuestDone = IsQuestDone,
    MatchesFilter = MatchesFilter,
    PlayerIdentity = PlayerIdentity,
}

-- Yards within which two steps count as the same place for closest task first.
local SAME_PLACE = 10

local function EvaluateSmart(self)
    local guide = self:GetActiveGuide()
    if not guide then return end
    local cdb = AetherGuideCharDB
    local steps = guide.steps
    local current = cdb.stepIndex or 1
    if current > #steps then return end -- guide finished

    local anchor = math.max(1, math.min(cdb.guideProgress[guide.id] or current, current))
    while anchor <= #steps and (IsStepDone(self, guide, anchor) or MovedPast(self, guide, anchor)) do
        anchor = anchor + 1
    end
    if anchor > #steps then
        -- Everything's done: let AdvanceStep finish the guide or chain on.
        cdb.stepIndex = #steps
        self:AdvanceStep()
        return
    end
    cdb.guideProgress[guide.id] = anchor

    local best, bestDist = anchor, self:GetDistanceToStep(steps[anchor]) or math.huge
    local currentStillGood, currentDist = false, nil
    local candidates, candidateDist = {}, {}
    if not IsOrderBarrier(steps[anchor].action) then
        local turnInWaiting = false
        candidates, candidateDist = {}, {}
        local last = math.min(#steps, anchor + SMART_WINDOW - 1)
        for i = anchor, last do
            local s = steps[i]
            if i > anchor and IsOrderBarrier(s.action) then break end
            if not IsStepDone(self, guide, i) then
                local doable = i == anchor
                if s.action == "COMPLETE" then
                    doable = doable or IsOnQuest(s.questId)
                elseif s.action == "TURNIN" then
                    doable = doable or IsReadyToTurnIn(s.questId)
                elseif s.action == "ACCEPT" then
                    doable = doable or (not turnInWaiting and self:QuestAvailability(s, guide) == "ok")
                end
                if doable then
                    local d = self:GetDistanceToStep(s) or math.huge
                    candidates[#candidates + 1] = i
                    candidateDist[#candidates] = d
                    if d < bestDist then best, bestDist = i, d end
                    if i == current then currentStillGood, currentDist = true, d end
                end
                if s.action == "TURNIN" then turnInWaiting = true end
            end
        end
    end

    -- Steps at the same place as the closest one (quest givers standing
    -- together) keep route order: take the first of them in the route.
    for k, i in ipairs(candidates) do
        if candidateDist[k] < bestDist + SAME_PLACE then
            best, bestDist = i, candidateDist[k]
            break
        end
    end

    -- Stay on the current task unless another is clearly closer.
    if currentStillGood and best ~= current and currentDist - bestDist < SWITCH_MARGIN then
        best = current
    end
    if self.CampaignIntelligence and self.CampaignIntelligence:Managed(guide) then
        best=self.CampaignIntelligence:Pick(guide,anchor,current,candidates)
    elseif self.GuideOptimization then
        local optimized = self.GuideOptimization:Pick(guide, anchor, candidates, current)
        if optimized then best = optimized end
    end
    if currentStillGood and best~=current and self.CampaignJourney
        and self.CampaignJourney:KeepFocus(guide,current) then return end
    if best == current then return end

    local finished = IsStepDone(self, guide, current)
    cdb.stepIndex = best
    local step = steps[best]
    self:SetWaypoint(step)
    if finished then PlayStepChime(8959) end
    self:FireEvent("STEP_CHANGED", guide, step, best)
end

-- Pause guide: the route stays where it is, nothing is ticked off and no
-- quests are taken or handed in for you, until you carry on (/ag pause).
function Engine:IsPaused()
    return AetherGuideCharDB ~= nil and AetherGuideCharDB.paused == true
end
-- While a run owns the return, an older control cannot unpause the
-- underlying chapter or skip a detour. The recovery page releases it first.
function Engine:RunOwnsReturn()
    local t=self.ConnectedTrip
    return t and t.RunHeld and t:RunHeld()
end
function Engine:SetPaused(on)
    if not on and self:RunOwnsReturn() then return false,"run" end
    if not AetherGuideCharDB then return end
    AetherGuideCharDB.paused = on and true or nil
    if not on then self:EvaluateProgress() end
    self:FireEvent("PAUSE_CHANGED", on and true or false)
end

local function EvaluateProgress(self)
    if self:IsPaused() then return end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return end
    if self.ClassProgression and self.ClassProgression:Finished() then
        self:ClearOwnedWaypoint()
        return
    end
    if not self.holdFocus and not self:IsSmartOrderOn() then
        local _,idx,g=self:GetActiveStep();local db=AetherGuideCharDB
        local anchor=g and db and db.guideProgress and db.guideProgress[g.id]
        if anchor and idx and idx>anchor and g.steps[anchor] then
            db.stepIndex=anchor;self:SetWaypoint(g.steps[anchor]);self:FireEvent("STEP_CHANGED",g,g.steps[anchor],anchor)
        end
    end
    if self.holdFocus or not self:IsSmartOrderOn() then
        -- A step picked by hand stays put until it's done; then smart order
        -- takes over again.
        if EvaluateInOrder(self) then self.holdFocus = false end
        if self.holdFocus or not self:IsSmartOrderOn() then
            if self.SkipChain then self.SkipChain:SyncShown() end
            return
        end
    end
    EvaluateSmart(self)
    if self.SkipChain then self.SkipChain:SyncShown() end
end

-- Time the actual evaluator only during a player-started calibration session.
function Engine:EvaluateProgress()
    if self.FoundationRecovery and self.FoundationRecovery.closed then return end
    if self.publishingStep then return self:DeferTransition("EvaluateProgress") end
    if self.saveBlocked then return end
    local perf = self.calibrationPerformance
    if not perf or not debugprofilestop then return EvaluateProgress(self) end
    local start = debugprofilestop()
    EvaluateProgress(self)
    local elapsed = debugprofilestop() - start
    if elapsed >= 0 then
        perf.calls = perf.calls + 1
        perf.totalMs = perf.totalMs + elapsed
        perf.maxMs = math.max(perf.maxMs, elapsed)
    end
end

function Engine:ValidateAllGuides()
    local report = {
        totalGuides = 0,
        totalSteps = 0,
        issues = {},
    }

    local validActions = {
        LEARN_PROFESSION=true,TRAIN_RANK=true,SKILL_TARGET=true,GATHER_LOOP=true,GATHER=true,CRAFT=true,LEARN_RECIPE=true,EVENT_WAIT=true,HANDIN=true, ACCEPT = true, COMPLETE = true, TURNIN = true, TRAVEL = true, CHECKLIST=true, ACQUIRE=true, EQUIP=true, REPUTATION=true, ATTUNE=true, INSTANCE=true, BOSS=true, ENCHANT=true,
        HEARTH = true, GRIND = true, BUY = true, TRAIN = true, FLY = true,
    }
    local validClasses = {
        WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true,
        SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true,
    }
    local function checkClasses(id, idx, filter)
        local list = type(filter) == "table" and filter or { filter }
        for _, c in ipairs(list) do
            if not validClasses[c] then
                table.insert(report.issues, ("[%s #%d] Unknown class '%s' in class filter."):format(id, idx, tostring(c)))
            end
        end
    end
    for id, guide in pairs(self:GetAllGuides()) do
        report.totalGuides = report.totalGuides + 1
        if guide.nextGuideId and guide.nextGuideId ~= "" and not self:GetGuide(guide.nextGuideId) then
            table.insert(report.issues, ("[%s] Unresolved nextGuideId '%s' (external module not loaded)."):format(id, guide.nextGuideId))
        end

        for idx, step in ipairs(guide.steps or {}) do
            report.totalSteps = report.totalSteps + 1
            if not step.action or not validActions[step.action] then
                table.insert(report.issues, ("[%s #%d] Invalid action '%s'."):format(id, idx, tostring(step.action)))
            end
            if (self.ValidateWaypoint and not self:ValidateWaypoint(step)) or (not self.ValidateWaypoint and (not step.zoneMapId or not step.x or not step.y) and not (step.gameWaypoint and step.questId)) then
                table.insert(report.issues, ("[%s #%d] Missing mapId or coordinates."):format(id, idx))
            end
            if (step.action == "ACCEPT" or step.action == "COMPLETE" or step.action == "TURNIN") and (not step.questId or step.questId <= 0) then
                table.insert(report.issues, ("[%s #%d] Missing valid questId."):format(id, idx))
            end
            if step.placeholder then
                table.insert(report.issues, ("[%s #%d] Marked placeholder step."):format(id, idx))
            end
            if step.zoneMapId == 1600 then
                table.insert(report.issues, ("[%s #%d] Placeholder zoneMapId 1600 detected."):format(id, idx))
            end
            if step.action == "GRIND" and not tonumber(step.level) then
                table.insert(report.issues, ("[%s #%d] GRIND step needs a level."):format(id, idx))
            end
            if step.action == "BUY" and not step.itemId then
                table.insert(report.issues, ("[%s #%d] BUY step needs an itemId."):format(id, idx))
            end
            if step.class ~= nil then
                checkClasses(id, idx, step.class)
            end
        end
    end

    return report
end

-- Guides you only follow on purpose: dungeon walkthroughs and class guides
-- (the Dungeons and classes pack). Zone suggestions, the first-login pick and
-- start anywhere never choose them; Walkthrough.lua opens a walkthrough when
-- you enter its dungeon.
function Engine:IsSideGuide(guide)
    local _,allowed=self:GuidePurpose(guide)
    return not allowed
end

function Engine:FindGuideForCurrentZone()
    if not C_Map or not C_Map.GetBestMapForUnit then return nil end
    local mapId = C_Map.GetBestMapForUnit("player")
    if not mapId then return nil end

    local playerFaction = UnitFactionGroup and UnitFactionGroup("player") or "Both"
    local playerLvl = UnitLevel and UnitLevel("player") or 1
    local activeGuide = self:GetActiveGuide()

    for _, guide in ipairs(self:GetOrderedGuides()) do
        local id = guide.id
        if (not activeGuide or activeGuide.id ~= id) and not self:IsSideGuide(guide)
            and (guide.faction == "Both" or guide.faction == playerFaction) then
            local minL = (guide.minLevel or 1) - 3
            local maxL = (guide.maxLevel or 60) + 4
            if playerLvl >= minL and playerLvl <= maxL then
                local firstIdx = self:FindApplicableStep(guide, 1, 1)
                local firstStep = firstIdx and guide.steps[firstIdx]
                if firstStep and firstStep.zoneMapId == mapId then
                    return guide
                end
            end
        end
    end
    return nil
end

local function ShouldAutoInteract()
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false end
    if Engine:IsPaused() then return false end
    if Engine.Conflicts and Engine.Conflicts.Yield and Engine.Conflicts:Yield() then return false end
    local active=Engine:GetActiveGuide(); if active and (active.experimental or active.pack=="endgame" or active.pack=="forever_extras" or active.pack=="professions") then return false end
    return AetherGuideDB and AetherGuideDB.autoInteract and not IsShiftKeyDown()
        and not (Engine.IsHardcoreProfile and Engine:IsHardcoreProfile())
end

-- Route quests: every quest the active guide picks up or hands in, so a
-- quest giver with several of them is done in one visit. Built once per guide.
local routeIndex = setmetatable({}, { __mode = "k" })
local function RouteIndex(guide)
    local idx = routeIndex[guide]
    if idx then return idx end
    idx = {}
    for i, step in ipairs(guide.steps or {}) do
        local qid = tonumber(step.questId)
        if qid and (step.action == "ACCEPT" or step.action == "TURNIN") then
            idx[qid] = idx[qid] or {}
            local list = step.action == "ACCEPT" and "accept" or "turnin"
            idx[qid][list] = idx[qid][list] or {}
            table.insert(idx[qid][list], i)
        end
    end
    routeIndex[guide] = idx
    return idx
end

-- The route's step for this quest and action that still counts: it applies
-- to you and you haven't skipped it.
function Engine:GetRouteQuestStep(questId, action)
    local guide = self:GetActiveGuide()
    questId = tonumber(questId)
    if not guide or not questId then return nil end
    local entry = RouteIndex(guide)[questId]
    local list = entry and entry[action == "ACCEPT" and "accept" or "turnin"]
    for _, i in ipairs(list or {}) do
        local step = guide.steps[i]
        if self:IsStepApplicable(step) and not self:IsStepSkipped(guide.id, i) then
            return step, i
        end
    end
    return nil
end

function Engine:WantsToAccept(questId)
    questId = tonumber(questId)
    if not questId or IsQuestDone(questId) or (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questId)) then
        return false
    end
    local guide = self:GetActiveGuide()
    local step = self:GetRouteQuestStep(questId, "ACCEPT")
    return step ~= nil and self:QuestAvailability(step, guide) == "ok"
end

function Engine:WantsToTurnIn(questId)
    questId = tonumber(questId)
    if not questId or IsQuestDone(questId) then return false end
    return self:GetRouteQuestStep(questId, "TURNIN") ~= nil
end

-- The gossip option a step asks for (e.g. "Take me to the ship") is only
-- picked for the step in focus.
local function HandleGossipShow()
    if not ShouldAutoInteract() or not C_GossipInfo then return end
    local step = Engine:GetActiveStep()
    if step and step.gossipOptionId and C_GossipInfo.SelectOption then
        C_GossipInfo.SelectOption(step.gossipOptionId)
        return
    end
    -- Hand in first: finishing a quest often opens the next one here.
    if C_GossipInfo.GetActiveQuests and C_GossipInfo.SelectActiveQuest then
        for _, info in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
            if info.isComplete and Engine:WantsToTurnIn(info.questID) then
                C_GossipInfo.SelectActiveQuest(info.questID)
                return
            end
        end
    end
    if C_GossipInfo.GetAvailableQuests and C_GossipInfo.SelectAvailableQuest then
        for _, info in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
            if Engine:WantsToAccept(info.questID) then
                C_GossipInfo.SelectAvailableQuest(info.questID)
                return
            end
        end
    end
end

-- The older quest greeting window (an NPC with only quests to offer).
local function HandleQuestGreeting()
    if not ShouldAutoInteract() then return end
    if GetNumActiveQuests and GetActiveTitle then
        for i = 1, GetNumActiveQuests() do
            local title, isComplete = GetActiveTitle(i)
            local qid = GetActiveQuestID and GetActiveQuestID(i)
            if isComplete and qid and Engine:WantsToTurnIn(qid) then
                SelectActiveQuest(i)
                return
            end
        end
    end
    if GetNumAvailableQuests and GetAvailableQuestInfo then
        for i = 1, GetNumAvailableQuests() do
            local _, _, _, _, qid = GetAvailableQuestInfo(i)
            if qid and Engine:WantsToAccept(qid) then
                SelectAvailableQuest(i)
                return
            end
        end
    end
end

local eventFrame = AetherGuide:EventFrame("Core")
AetherGuide.SafeRegister(eventFrame, "ADDON_LOADED")
AetherGuide.SafeRegister(eventFrame, "PLAYER_LOGIN")
AetherGuide.SafeRegister(eventFrame, "PLAYER_LOGOUT")
AetherGuide.SafeRegister(eventFrame, "ZONE_CHANGED_NEW_AREA")
AetherGuide.SafeRegister(eventFrame, "QUEST_ACCEPTED")
AetherGuide.SafeRegister(eventFrame, "QUEST_REMOVED")
AetherGuide.SafeRegister(eventFrame, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(eventFrame, "UNIT_QUEST_LOG_CHANGED")
AetherGuide.SafeRegister(eventFrame, "QUEST_TURNED_IN")
AetherGuide.SafeRegister(eventFrame, "GOSSIP_SHOW")
AetherGuide.SafeRegister(eventFrame, "QUEST_GREETING")
AetherGuide.SafeRegister(eventFrame, "QUEST_DETAIL")
AetherGuide.SafeRegister(eventFrame, "QUEST_PROGRESS")
AetherGuide.SafeRegister(eventFrame, "QUEST_COMPLETE")
AetherGuide.SafeRegister(eventFrame, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(eventFrame, "BAG_UPDATE_DELAYED")
AetherGuide.SafeRegister(eventFrame, "UPDATE_FACTION")
AetherGuide.SafeRegister(eventFrame, "PLAYER_EQUIPMENT_CHANGED")
AetherGuide.SafeRegister(eventFrame, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(eventFrame, "TRAINER_CLOSED")
AetherGuide.SafeRegister(eventFrame, "TAXIMAP_OPENED")
AetherGuide.SafeRegister(eventFrame, "HEARTHSTONE_BOUND")
AetherGuide.SafeRegisterUnit(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")

local HEARTHSTONE_SPELL_ID = 8690

-- TRAVEL steps finish on arrival, so check position once a second while one
-- is active. Other step types are event-driven. The ticker is only about
-- where you are (quest, level and other events check everything else), so
-- it does nothing while you stand still on the same step.
local STILL_YARDS = 3
local function StartTravelTicker()
    if not C_Timer or not C_Timer.NewTicker then return end
    local ticks = 0
    local last = {}
    C_Timer.NewTicker(1, Engine:Guard("ticker", function()
        ticks = ticks + 1
        local step = Engine:GetActiveStep()
        if step and step.arrivalMapId and (step.action == "FLY" or step.action == "HEARTH") then
            Engine:EvaluateProgress()
            return
        end
        local travel = step and step.action == "TRAVEL"
        -- The closest task changes as you move.
        if not travel and not (ticks % 2 == 0 and Engine:IsSmartOrderOn() and not Engine.holdFocus) then return end
        local cont, x, y = Engine:GetPlayerWorldPos()
        if cont ~= nil and last.step == step and last.cont == cont
            and math.abs(x - last.x) + math.abs(y - last.y) < STILL_YARDS then
            return
        end
        last.step, last.cont, last.x, last.y = step, cont, x, y
        Engine:EvaluateProgress()
    end))
end

eventFrame:SetScript("OnEvent", Engine:Guard("events", function(_, event, arg1, arg2, arg3)
    Engine:FireEvent("PROGRESS_INPUT_CHANGED",event)
    if event == "PLAYER_LOGOUT" then
        Engine:SaveRouteLayouts()
        return
    elseif event == "TRAINER_CLOSED" then
        FlagActiveStep("TRAIN", function(step) return not step.profession end)
        return
    elseif event == "TAXIMAP_OPENED" then
        FlagActiveStep("FLY", function(step) return not step.arrivalMapId end)
        return
    elseif event == "HEARTHSTONE_BOUND" then
        FlagActiveStep("HEARTH", function(step)
            if step.hearth ~= "SET" then return false end
            if not step.bindNearStep then return true end
            local map = C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player"))
            if map ~= step.zoneMapId then return false end
            local distance = Engine:GetDistanceToStep(step)
            return distance ~= nil and distance <= 60
        end)
        return
    elseif event == "UPDATE_FACTION" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
        if Engine:GetActiveGuide() then Engine:RequestProgressEvaluation() end
        return
    elseif event == "PLAYER_LEVEL_UP" then
        Engine.knownLevel = tonumber(arg1)
        Engine:EvaluateProgress()
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg3 == HEARTHSTONE_SPELL_ID then
            FlagActiveStep("HEARTH", function(step) return step.hearth ~= "SET" and not step.arrivalMapId end)
        end
        return
    end

    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        -- Damaged saved values are set aside before anything here reads them
        -- (Quarantine.lua, SavedShapes.lua).
        if Engine.Quarantine and Engine.Quarantine.RunEarly then
            local ok, err = pcall(Engine.Quarantine.RunEarly, Engine.Quarantine)
            if not ok and Engine.ReportError then Engine:ReportError("checking saved data", err) end
        end
        if type(AetherGuideDB) == "table" then
            MigrateLook(AetherGuideDB)
            AetherGuideDB = CopyDefaults(DEFAULTS, AetherGuideDB)
        else
            AetherGuideDB = CopyDefaults(DEFAULTS, {})
            AetherGuideDB.lookVersion = 2
            AetherGuideDB.firstRun, AetherGuideDB.seenNews = true, "3.6"
            AetherGuideDB.glass.bgColor, AetherGuideDB.glass.themeKey = { 0.04, 0.035, 0.03 }, "goldtrim"
        end
        AetherGuideCharDB = CopyDefaults(CHAR_DEFAULTS, AetherGuideCharDB)
        Engine:MigrateMergedSettings(AetherGuideDB, AetherGuideCharDB)
        for _, def in ipairs(Engine.settingDefs or {}) do
            if AetherGuideDB[def.key] == nil and def.default ~= nil and not def.hardcoreOnly then AetherGuideDB[def.key] = def.default end
        end
        -- Private settings use a detached view until the event hub closes the session.
        if Engine.CharacterSettings then Engine.CharacterSettings:Apply() end
        if Engine.Startup then Engine.Startup:Mark("core") end

    elseif event == "PLAYER_LOGIN" then
        -- The first frame (6.0 final #28): the step, the arrow and the quest
        -- come first. The terrain route hint and the extra note lines need
        -- reference data that compiles when it is first asked for, so they
        -- wait a third of a second and then fill in one piece a frame (the
        -- staged jobs of Foundation.lua), instead of all in the frame you log
        -- in on. (Without game timers they are never held back.)
        if C_Timer and C_Timer.After then
            Engine.loginQuiet, Engine.loginQuietHint = true, true
            C_Timer.After(Engine.LOGIN_QUIET_SECONDS, Engine:Guard("login quiet", function() Engine:FinishLoginQuiet() end))
        end
        Engine:LoadQuestHistory()
        -- Tried on a copy first (Resilience.lua, 9126).
        if not Engine.FoundationSaves then
            if Engine.Resilience and Engine.Resilience.UpgradeProgress then
                if not Engine.Resilience.UpgradeProgress() then return end
            else Engine:MigrateDevelopmentState() end
        end
        Engine:LoadDemandModules()
        if Engine.ReferenceWorld and Engine:GetSetting("experimentalRoutes") then Engine.ReferenceWorld:Load("AetherGuide_Experimental") end
        if Engine.ExperimentalGuideIDs and Engine.ExperimentalGuideIDs[AetherGuideCharDB.activeGuideId or ""] and not Engine:GetSetting("experimentalRoutes") then AetherGuideCharDB.activeGuideId=nil;AetherGuideCharDB.stepIndex=1 end
        if Engine.LoadSavedImports then
            Engine:LoadSavedImports()
        end
        local resume=Engine:GetActiveGuide()
        if resume and Engine.JourneyState and not Engine.JourneyState:CheckResume(resume) then
            Engine.reviewGuide=resume.id
        end
        Engine:SaveRouteLayouts()
        local saved = Engine:GetActiveGuide()
        if saved and saved.experimental and (not Engine:GetSetting("experimentalRoutes") or (UnitFactionGroup and saved.faction~="Both" and saved.faction~=UnitFactionGroup("player"))) then AetherGuideCharDB.activeGuideId=nil; AetherGuideCharDB.stepIndex=1;saved=nil end
        if saved then
            Engine:ReconcileRouteLayout(saved)
            local idx = math.min(AetherGuideCharDB.stepIndex or 1, #saved.steps + 1)
            AetherGuideCharDB.stepIndex = Engine:FindApplicableStep(saved, idx, 1) or (#saved.steps + 1)
        end
        if Engine.Startup and Engine:GetActiveGuide() then
            Engine.Startup:Mark("chapter",AetherGuideCharDB.activeGuideId,AetherGuideCharDB.stepIndex)
        end
        if Engine.Startup and not Engine:GetActiveGuide() and AetherGuideCharDB.activeGuideId
            and not Engine.reviewGuide and InCombatLockdown and InCombatLockdown() then
            Engine.Startup:Retry()
        end
        Engine:FireEvent("ENGINE_READY")
        Engine:RefreshPassedPoint(Engine:GetActiveGuide())
        local step, idx, active = Engine:GetActiveStep()
        if Engine.JourneyState and active then Engine.JourneyState:Publish(active,step,idx) end
        if step then
            Engine:SetWaypoint(step)
        elseif Engine.reviewGuide then
            Engine:ClearOwnedWaypoint()
            Engine:Print(L["The saved objective changed. Restore the matching chapter or select a step to continue. Your place has been kept."])
        elseif AetherGuideCharDB.activeGuideId and not active and not (Engine.Startup and Engine.Startup.waiting) then
            Engine:ClearOwnedWaypoint()
            Engine:Print(L["Saved chapter unavailable. Check the content folder. Your position has been kept."])
        end
        Engine:EvaluateProgress()
        if Engine.Startup then Engine.Startup:Observe() end
        StartTravelTicker()
        -- One-time tip about closest task first (shown once per account).
        if AetherGuideDB and not AetherGuideDB.smartTipShown and not AetherGuideCharDB.activeGuideId then
            AetherGuideDB.smartTipShown = true
            local function Tip()
                AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText(L["the tracker reads your quest log, skips what you've done and points at the closest thing you can do. Prefer strict step-by-step order? Type |cffffd966/ag smart|r. Something looks wrong? |cffffd966/ag bug|r."]))
            end
            if C_Timer and C_Timer.After then C_Timer.After(6, Tip) else Tip() end
        end

    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if Engine:GetActiveGuide() then Engine:RequestProgressEvaluation() end
        if AetherGuideDB and AetherGuideDB.autoSuggestZone and not (Engine.JourneyState and Engine.JourneyState:IsOnHold()) then
            local suggested = Engine:FindGuideForCurrentZone()
            if suggested and not (AetherGuideCharDB.dismissedZonePrompts and AetherGuideCharDB.dismissedZonePrompts[suggested.id]) then
                Engine:FireEvent("ZONE_GUIDE_SUGGESTED", suggested)
            end
        end

    elseif event == "GOSSIP_SHOW" then
        HandleGossipShow()

    elseif event == "QUEST_GREETING" then
        HandleQuestGreeting()

    elseif event == "QUEST_DETAIL" then
        if ShouldAutoInteract() and Engine:WantsToAccept(GetQuestID()) then
            AcceptQuest()
        end

    elseif event == "QUEST_PROGRESS" then
        if ShouldAutoInteract() and Engine:WantsToTurnIn(GetQuestID()) and IsQuestCompletable() then
            CompleteQuest()
        end

    elseif event == "QUEST_COMPLETE" then
        if ShouldAutoInteract() then
            local qid = GetQuestID()
            local step = Engine:WantsToTurnIn(qid) and Engine:GetRouteQuestStep(qid, "TURNIN")
            if step then
                local numChoices = GetNumQuestChoices()
                if numChoices <= 1 then
                    GetQuestReward(1)
                else
                    local pick = Engine.JourneyState and Engine.JourneyState:ChooseReward(step,numChoices)
                    if pick then
                        GetQuestReward(pick)
                    end
                end
            end
        end

    elseif event == "QUEST_TURNED_IN" then
        -- Optional records cannot interrupt progress after the hub accepts a receipt.
        if Engine.GuideEvidence and not Engine.disabledFeatures.GuideEvidence then
            local _,i,g=Engine:GetActiveStep()
            local ok,err=pcall(Engine.GuideEvidence.EventReceipt,Engine.GuideEvidence,tonumber(arg1),g,i)
            if not ok then pcall(Engine.FeatureFailed,Engine,"GuideEvidence",err) end
        end
        if Engine.Adaptive and not Engine.disabledFeatures.Adaptive then
            local ok,err=pcall(Engine.Adaptive.RecordHandin,Engine.Adaptive,tonumber(arg1))
            if not ok then pcall(Engine.FeatureFailed,Engine,"Adaptive",err) end
        end
        if tonumber(arg1) then Engine.completedQuests[tonumber(arg1)] = true end
        if Engine.RuntimeHealth then Engine.RuntimeHealth:Decision() end
        Engine:EvaluateProgress()

    elseif event == "UNIT_QUEST_LOG_CHANGED" then
        if arg1 == "player" then Engine:RequestProgressEvaluation() end

    else
        Engine:RequestProgressEvaluation()
    end
end))

Engine:RegisterCallback("ENGINE_READY", function()
    if Engine.JourneyState and Engine.JourneyState:IsStopped() then return end
    if not AetherGuideCharDB.activeGuideId then
        if Engine.CampaignJourney and Engine.CampaignJourney:Starter() then
            Engine:Print(L["Open /ag journey to preview your starting area."])
            return
        end
        local playerFaction = UnitFactionGroup and UnitFactionGroup("player") or "Both"
        local zoneMatch = Engine:FindGuideForCurrentZone()
        if zoneMatch then
            Engine:SelectGuide(zoneMatch.id)
            return
        end
        for _, guide in ipairs(Engine:GetOrderedGuides()) do
            local id = guide.id
            if (guide.faction == playerFaction or guide.faction == "Both") and not Engine:IsSideGuide(guide) then
                Engine:SelectGuide(id)
                break
            end
        end
    end
end)

---------------------------------------------------------------------------
-- /ag bug: everything we need to look into a problem, as plain text to copy.
---------------------------------------------------------------------------
local function AddOnVersion(name)
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local ok, v = pcall(meta or function() end, name, "Version")
    return ok and v or nil
end

-- Rough size of each saved-data key (strings, numbers and table entries),
-- largest first, for the bug report. Stops counting a key past a limit.
function Engine:SavedDataSizes(max)
    local db, out = AetherGuideDB, {}
    if type(db) ~= "table" then return out end
    local function walk(v, budget, seen)
        local t = type(v)
        if t == "string" then return #v + 24, budget - 1 end
        if t ~= "table" then return 16, budget - 1 end
        if seen[v] or budget <= 0 then return 0, budget end
        seen[v] = true
        local bytes = 40
        for k, x in pairs(v) do
            if budget <= 0 then break end
            local a, b
            a, budget = walk(k, budget, seen); b, budget = walk(x, budget, seen)
            bytes = bytes + a + b + 8
        end
        return bytes, budget
    end
    for k, v in pairs(db) do
        if type(v) == "table" then
            local bytes = walk(v, 200000, {})
            out[#out + 1] = { key = tostring(k), bytes = bytes }
        end
    end
    table.sort(out, function(a, b) return a.bytes > b.bytes end)
    for i = #out, (max or #out) + 1, -1 do out[i] = nil end
    return out
end

function Engine:BuildBugReport()
    local lines = {}
    local function add(fmt, ...) lines[#lines + 1] = fmt:format(...) end
    add("AetherGuide bug report (paste it on our Discord: %s)", self.DISCORD or "")
    -- The guides come in the content folder (AetherGuide_Content); the campaign
    -- inside it keeps its own route version, so both are shown.
    local content = AddOnVersion("AetherGuide_Content")
    local campaign = AddOnVersion("AetherGuide_Campaign")
    local guides = content and (campaign and ("Content %s (campaign routes %s)"):format(content, campaign)
        or ("Content %s"):format(content))
        or ("Campaign %s"):format(tostring(campaign or "not loaded"))
    -- The release and the exact build installed (a test build has its own id).
    add("AetherGuide %s (build %s, engine %d)  ·  %s  ·  Fantasy Glass UI %s",
        tostring(self.PRODUCT_VERSION or "?"), tostring(self.BuildId and (self:BuildId()) or AddOnVersion("AetherGuide") or "?"),
        self.ENGINE_VERSION or 0, guides,
        tostring(AddOnVersion("FantasyGlassUI") or "not loaded"))
    if GetBuildInfo then
        local version, build, _, toc = GetBuildInfo()
        add("Game %s (%s), interface %s", tostring(version), tostring(build), tostring(toc))
    end
    local level = UnitLevel and UnitLevel("player") or 0
    -- (UnitClass and UnitClass(...) keeps only the first result, so call them directly.)
    local class, race
    if UnitClass then class = select(2, UnitClass("player")) end
    if UnitRace then race = select(2, UnitRace("player")) end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    add("Character: level %d %s %s (%s)", level, tostring(race), tostring(class), tostring(faction))

    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = mapId and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    local info = mapId and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    add("Where: %s (map %s) at %.1f, %.1f", tostring(info and info.name or "?"), tostring(mapId),
        pos and pos.x * 100 or 0, pos and pos.y * 100 or 0)

    local step, idx, guide = self:GetActiveStep()
    if guide then
        add("Guide: %s (%s), step %d of %d, progress mark %s", guide.title or "?", guide.id,
            idx or 0, #guide.steps, tostring(AetherGuideCharDB and AetherGuideCharDB.guideProgress[guide.id]))
    else
        add("Guide: none selected")
    end
    if step then
        add("Step: %s quest %s at map %s %.1f, %.1f", tostring(step.action), tostring(step.questId or "-"),
            tostring(step.zoneMapId), tonumber(step.x) or 0, tonumber(step.y) or 0)
        if self.BugButton then
            local ok, extra = pcall(self.BugButton.StepLines, self.BugButton)
            if ok and type(extra) == "table" then for _, line in ipairs(extra) do lines[#lines+1] = line end end
        end
        add("Note: %s", tostring(step.note or ""))
        if step.questId then
            add("Quest state: in log %s, completed %s", tostring(C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(step.questId) or false),
                tostring(self:IsQuestDone(step.questId)))
        end
    end
    local count = 0
    for _ in pairs(self.completedQuests or {}) do count = count + 1 end
    for _, h in ipairs(self.trackerHides or {}) do add("Tracker hidden by: %s", h) end
    if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
        UpdateAddOnMemoryUsage(); local kb=0; local count=0
        local game=_G.C_AddOns;if game and game.GetNumAddOns and game.GetAddOnInfo then for i=1,game.GetNumAddOns() do local name=game.GetAddOnInfo(i); if name and name:match("^AetherGuide") then kb=kb+(GetAddOnMemoryUsage(name) or 0);count=count+1 end end end
        add("AetherGuide memory: %.1f KiB across %d installed components",kb,count)
        -- The game's figure counts garbage not yet cleared, so it swings a lot.
        -- Out of combat, clear it once and give the figure that stays.
        if collectgarbage and not (InCombatLockdown and InCombatLockdown()) then
            pcall(collectgarbage, "collect"); UpdateAddOnMemoryUsage(); local after=0
            if game and game.GetNumAddOns and game.GetAddOnInfo then for i=1,game.GetNumAddOns() do local name=game.GetAddOnInfo(i); if name and name:match("^AetherGuide") then after=after+(GetAddOnMemoryUsage(name) or 0) end end end
            add("AetherGuide memory after clearing garbage: %.1f KiB", after)
        end
        if self.TalentMarks and self.TalentMarks.ReportLine then
            add("%s", self.TalentMarks:ReportLine())
            for _, l in ipairs(self.TalentMarks.lastScan or {}) do add("  %s", l) end
        end
        local big = self.SavedDataSizes and self:SavedDataSizes(5) or {}
        if #big > 0 then
            local parts = {}
            for _, b in ipairs(big) do parts[#parts + 1] = ("%s %.0f KiB"):format(b.key, b.bytes / 1024) end
            add("Largest saved data: %s", table.concat(parts, ", "))
        end
    end
    if self.ModuleHealth then
        local ready,failed,deferred,bytes=0,0,0,0
        for _,m in ipairs(self:ModuleHealth()) do
            bytes=bytes+(m.sourceBytes or 0)
            if m.state=="ready" then ready=ready+1 elseif m.state=="failed" then failed=failed+1;add("Module %s: %s",m.name,tostring(m.error)) else deferred=deferred+1 end
        end
        add("Modules: %d ready, %d failed, %d deferred · %.1f KiB retained source",ready,failed,deferred,bytes/1024)
    end
    add("API %d · route schema %d · save schema %d", self.API_VERSION or 0, self.ROUTE_SCHEMA_VERSION or 0, self.SAVE_SCHEMA_VERSION or 0)
    -- Providers that failed, sent malformed records or took an id twice (9.0 F10).
    if self.ProviderDiagnosticLines then
        for _, l in ipairs(self:ProviderDiagnosticLines(8)) do add("Provider: %s", l) end
    end
    if guide then local done,total=self:GetApplicableProgress(guide); add("Applicable progress: %d/%d",done,total) end
    add("Smart order %s%s  ·  %d quests in history", self:IsSmartOrderOn() and "on" or "off",
        self.holdFocus and " (holding a step you picked)" or "", count)
    if self.Feedback then -- Feedback.lua: the player's own step notes
        local ok, extra = pcall(self.Feedback.ReportLines, self.Feedback)
        if ok and type(extra) == "table" then for _, line in ipairs(extra) do lines[#lines + 1] = line end end
    end
    if #self.errorLog == 0 then
        add("Errors: none this session")
    else
        add("Errors this session:")
        for _, e in ipairs(self.errorLog) do
            add("  [%s] x%d: %s", e.where, e.count, e.msg)
        end
    end
    return table.concat(lines, "\n")
end
