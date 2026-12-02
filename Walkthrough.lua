-- AetherGuide/Walkthrough.lua
-- Dungeon walkthroughs (guide.kind = "walkthrough", from the Dungeons and
-- classes pack): when you enter a dungeon that has one, AetherGuide switches
-- to it (or offers it, with the setting off), shows the boss list and tips
-- under the step, ticks bosses off as they die, and goes back to your route
-- when you leave.
--
-- Guide fields read here (see docs/2.0-CONTRIBUTING.md):
--   instanceId = 36           the dungeon's instance ID (GetInstanceInfo, 8th value)
--   mapIds = { 291, 292 }     its maps (floors), used when the instance ID doesn't match
--   bosses = { { name = "...", npcId = 123, encounterId = 456, where = "..." }, ... }
--   tips = { { text = "..." }, ... }  (or plain strings)
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local WT = {}
Engine.Walkthrough = WT

WT.NEW_RUN_AFTER = 2 * 60 * 60 -- seconds: boss kills older than this start a new run
WT.BOSSES_SHOWN = 4            -- bosses named in the line under the step

Engine:RegisterSetting({
    key = "walkthroughSwitch", section = "quests",
    label = "Switch to dungeon walkthroughs",
    tooltip = "When you enter a dungeon that has a walkthrough, switch to it, and back to your route when you leave. Off: you're asked first.",
    default = true,
})

local function Say(text) if print then print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end end
local function Now() return time and time() or 0 end

local function FactionFits(guide)
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return not guide.faction or guide.faction == "Both" or not faction or guide.faction == faction
end

---------------------------------------------------------------------------
-- Which dungeon you're in, and its walkthrough
---------------------------------------------------------------------------
-- Are you in a dungeon or raid, and its instance ID and map.
function WT:CurrentInstance()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    if not inside or (kind ~= "party" and kind ~= "raid") then return false end
    local instanceId
    if GetInstanceInfo then
        local info = { pcall(GetInstanceInfo) }
        if info[1] then instanceId = tonumber(info[9]) end -- the 8th value
    end
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or nil
    return true, instanceId, mapId
end

-- The walkthrough for an instance ID (or, failing that, one of its maps).
function WT:FindFor(instanceId, mapId)
    local byMap
    if self.indexRevision~=Engine.registryRevision then
        self.indexRevision=Engine.registryRevision; self.index={}
        for _,g in pairs(Engine:GetAllGuides()) do if g.kind=="walkthrough" then self.index[#self.index+1]=g end end
        table.sort(self.index,function(a,b) return a.id<b.id end)
    end
    for _, g in ipairs(self.index) do
        if FactionFits(g) then
            if instanceId and tonumber(g.instanceId) == instanceId then return g end
            if mapId and not byMap and type(g.mapIds) == "table" then
                for _, m in ipairs(g.mapIds) do
                    if tonumber(m) == mapId then byMap = g end
                end
            end
        end
    end
    return byMap
end

---------------------------------------------------------------------------
-- Bosses killed in this run (per character)
---------------------------------------------------------------------------
local function Runs()
    local cdb = AetherGuideCharDB
    if not cdb then return {} end
    cdb.walkthroughRuns = cdb.walkthroughRuns or {}
    return cdb.walkthroughRuns
end

function WT:Run(guide)
    local runs = Runs()
    runs[guide.id] = runs[guide.id] or { at = Now(), killed = {} }
    return runs[guide.id]
end

-- A fresh run when you come back after a while, or after every boss is down.
function WT:MaybeNewRun(guide)
    local run = Runs()[guide.id]
    if not run then return true end
    -- A run with every boss dead, or one last touched long ago, is over: entering
    -- again starts a new one. (The game doesn't say when an instance resets, so
    -- this is a best guess; /ag resetdungeon clears the tracking by hand.)
    local all = type(guide.bosses) == "table" and #guide.bosses > 0
    for i = 1, all and #guide.bosses or 0 do
        if not run.killed[i] then all = false break end
    end
    if all or Now() - (run.at or 0) > self.NEW_RUN_AFTER then
        Runs()[guide.id] = nil
        return true
    end
    return false
end

-- Mark a boss down by its encounter ID, name or NPC ID. Returns its index.
function WT:BossDown(guide, encounterId, name, npcId)
    if type(guide) ~= "table" or type(guide.bosses) ~= "table" then return nil end
    local lname = type(name) == "string" and name:lower() or nil
    for i, b in ipairs(guide.bosses) do
        local hasIds=(encounterId and b.encounterId) or (npcId and b.npcId)
        local match = (encounterId and b.encounterId and tonumber(b.encounterId) == tonumber(encounterId))
            or (npcId and b.npcId and tonumber(b.npcId) == tonumber(npcId))
            or (not hasIds and lname and type(b.name) == "string" and b.name:lower() == lname)
        if match then
            local run = self:Run(guide)
            run.at = Now()
            if run.killed[i] then return i end
            run.killed[i] = true
            local n = 0
            for k = 1, #guide.bosses do if run.killed[k] then n = n + 1 end end
            Say((L["boss down: %s (%d of %d)."]):format(b.name or "?", n, #guide.bosses))
            local step, idx, g = Engine:GetActiveStep()
            if g == guide then Engine:FireEvent("STEP_CHANGED", g, step, idx) end
            return i
        end
    end
    return nil
end

function WT:IsKilled(guide, i)
    local run = Runs()[guide.id]
    return run and run.killed[i] == true or false
end

---------------------------------------------------------------------------
-- Lines under the step: bosses left, and the tips
---------------------------------------------------------------------------
local function TipText(t) return type(t) == "table" and t.text or t end

function WT:BossLine(guide)
    if type(guide.bosses) ~= "table" or #guide.bosses == 0 then return nil end
    local left, done = {}, 0
    for i, b in ipairs(guide.bosses) do
        if self:IsKilled(guide, i) then done = done + 1 else left[#left + 1] = b.name or "?" end
    end
    if #left == 0 then
        return (AetherGuide:ThemeText(L["|cff66ff99Bosses:|r all %d down."])):format(#guide.bosses)
    end
    local shown = {}
    for i = 1, math.min(#left, self.BOSSES_SHOWN) do shown[i] = left[i] end
    local more = #left > #shown and (L[" (+%d more)"]):format(#left - #shown) or ""
    local count = done > 0 and (L[", %d of %d down"]):format(done, #guide.bosses) or ""
    return (AetherGuide:ThemeText(L["|cffffd966Bosses left:|r %s%s%s."])):format(table.concat(shown, " > "), more, count)
end

-- Tips show on the walkthrough's first step and at the entrance, leaving out
-- any the step's own warning already gives (it's shown once, by Danger.lua).
function WT:TipLines(guide, step, idx)
    if type(guide.tips) ~= "table" or #guide.tips == 0 then return nil end
    local first = Engine:FindApplicableStep(guide, 1, 1)
    if not (idx == first or step.action == "TRAVEL") then return nil end
    local warn = Engine.GetStepWarning and Engine:GetStepWarning(step) or step.warn
    local out = {}
    for _, t in ipairs(guide.tips) do
        local text = TipText(t)
        if type(text) == "string" and text ~= "" and not (warn and warn:find(text, 1, true)) then
            out[#out + 1] = AetherGuide:ThemeText(L["|cff99ccffTip:|r "]) .. text
        end
    end
    return #out > 0 and table.concat(out, "\n") or nil
end

Engine:RegisterNoteLine("walkthrough", function(step, guide, idx)
    if type(guide) ~= "table" or guide.kind ~= "walkthrough" or type(step) ~= "table" then return nil end
    local lines = {}
    lines[#lines + 1] = WT:BossLine(guide)
    lines[#lines + 1] = WT:TipLines(guide, step, idx)
    return #lines > 0 and table.concat(lines, "\n") or nil
end, 10)

---------------------------------------------------------------------------
-- Switching in and out
---------------------------------------------------------------------------
local pendingEnter = false

function WT:Open(guide)
    local cdb = AetherGuideCharDB
    if not cdb then return end
    local active = Engine:GetActiveGuide()
    if active and active.id == guide.id then return end
    -- Remember your route (not another walkthrough) to come back to.
    if active and not Engine:IsSideGuide(active) then
        cdb.walkthroughReturn = { guideId = active.id, walkthrough = guide.id }
    elseif cdb.walkthroughReturn then
        cdb.walkthroughReturn.walkthrough = guide.id
    end
    if self:MaybeNewRun(guide) and cdb.guideProgress then
        -- A new run starts the walkthrough from the top (quests you've done still tick off).
        cdb.guideProgress[guide.id] = nil
        if cdb.skippedSteps then cdb.skippedSteps[guide.id] = nil end
    end
    self:Run(guide)
    Engine:SelectGuide(guide.id)
    local back = cdb.walkthroughReturn and Engine:GetGuide(cdb.walkthroughReturn.guideId)
    if Engine.ShowRouteNotice then
        Engine:ShowRouteNotice({
            id = "walkthrough",
            text = back and (L["%s: walkthrough on. You'll go back to %s when you leave."]):format(guide.dungeon or guide.title, back.title or back.id)
                or (L["%s: walkthrough on."]):format(guide.dungeon or guide.title),
            buttons = back and { { text = L["Back to my route"], fn = function() WT:Return() end } } or nil,
            timeout = 20,
        })
    end
end

-- Back to the route you were on before the walkthrough.
function WT:Return()
    local cdb = AetherGuideCharDB
    local r = cdb and cdb.walkthroughReturn
    if not r then return false end
    cdb.walkthroughReturn = nil
    local active = Engine:GetActiveGuide()
    -- Only if you're still on the walkthrough: a route you picked yourself stays.
    if active and active.id ~= r.walkthrough then return false end
    local g = Engine:GetGuide(r.guideId)
    if not g then return false end
    Engine:SelectGuide(g.id)
    Say((L["back to %s."]):format(g.title or g.id))
    return true
end

function WT:Check()
    local inside, instanceId, mapId = self:CurrentInstance()
    if inside and InCombatLockdown and InCombatLockdown() then pendingEnter=true;return end
    if inside and Engine.LoadAdaptivePack then Engine:LoadAdaptivePack("AetherGuide_DungeonsAndClasses") end
    local guide = inside and self:FindFor(instanceId, mapId) or nil
    self:WatchKills(guide ~= nil)
    if not inside then
        pendingEnter = false
        return self:Return()
    end
    if not guide then return end
    local active = Engine:GetActiveGuide()
    if active and active.id == guide.id then return end
    if InCombatLockdown and InCombatLockdown() then
        pendingEnter = true
        return
    end
    pendingEnter = false
    if Engine:GetSetting("walkthroughSwitch") ~= false then
        self:Open(guide)
    elseif Engine.ShowRouteNotice then
        Engine:ShowRouteNotice({
            id = "walkthrough",
            text = (L["There's a walkthrough for %s."]):format(guide.dungeon or guide.title),
            buttons = { { text = L["Not now"] }, { text = L["Open it"], fn = function() WT:Open(guide) end } },
        })
    end
end

---------------------------------------------------------------------------
-- Boss kills: ENCOUNTER_END where the client has it, and a creature dying
-- (combat log) for bosses with an NPC ID. The combat log is only watched
-- inside a dungeon that has a walkthrough.
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
WT.frame = events
local watching = false
function WT:WatchKills(on)
    if on == watching then return end
    watching = on
    if on then
        events:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    elseif events.UnregisterEvent then
        events:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    end
end

local function NpcIdFromGUID(guid)
    if type(guid) ~= "string" then return nil end
    -- Creature-0-[server]-[instance]-[zone]-[npc id]-[spawn]
    local kind, _, _, _, _, npcId = guid:match("^(%a+)%-([^-]*)%-([^-]*)%-([^-]*)%-([^-]*)%-([^-]*)")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(npcId) end
    return nil
end
WT.NpcIdFromGUID = NpcIdFromGUID

local function ActiveWalkthrough()
    local g = Engine:GetActiveGuide()
    return g and g.kind == "walkthrough" and g or nil
end

events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("ENCOUNTER_END")
events:SetScript("OnEvent", Engine:Guard("walkthrough", function(_, event, ...)
    if event == "ENCOUNTER_END" then
        local encounterId, name, _, _, success = ...
        local g = ActiveWalkthrough()
        if g and success == 1 then WT:BossDown(g, encounterId, name, nil) end
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if not CombatLogGetCurrentEventInfo then return end
        local _, sub, _, _, _, _, _, destGUID, destName = CombatLogGetCurrentEventInfo()
        if sub ~= "UNIT_DIED" then return end
        local g = ActiveWalkthrough()
        local npcId = NpcIdFromGUID(destGUID)
        if g and npcId then WT:BossDown(g, nil, nil, npcId) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingEnter then WT:Check() end
    else
        -- The instance details settle a moment after the loading screen.
        if C_Timer and C_Timer.After then
            C_Timer.After(1, Engine:Guard("walkthrough", function() WT:Check() end))
        else
            WT:Check()
        end
    end
end))

---------------------------------------------------------------------------
-- /ag bosses
---------------------------------------------------------------------------
Engine:RegisterSlash("bosses", function(rest)
    local g = ActiveWalkthrough()
    if not g then
        local inside, id, map = WT:CurrentInstance()
        g = inside and WT:FindFor(id, map) or nil
    end
    if not g then
        Say(L["you're not on a dungeon walkthrough. Enter a dungeon that has one, or pick one from the guide list."])
        return
    end
    if (rest or ""):lower() == "reset" then
        Runs()[g.id] = nil
        Say((L["boss list for %s cleared."]):format(g.dungeon or g.title))
        local step, idx = Engine:GetActiveStep()
        Engine:FireEvent("STEP_CHANGED", g, step, idx)
        return
    end
    Say((L["%s bosses, in the usual order:"]):format(g.dungeon or g.title))
    for i, b in ipairs(g.bosses or {}) do
        local mark = WT:IsKilled(g, i) and AetherGuide:ThemeText(L["|cff66ff99(down)|r "]) or ""
        print(("  %d. %s%s%s"):format(i, mark, b.name or "?", b.where and (" - " .. b.where) or ""))
    end
    for _, t in ipairs(g.tips or {}) do
        local text = TipText(t)
        if type(text) == "string" then print("  " .. AetherGuide:ThemeText(L["|cff99ccffTip:|r "]) .. text) end
    end
end, "the dungeon's bosses and tips; /ag bosses reset starts the list over")
