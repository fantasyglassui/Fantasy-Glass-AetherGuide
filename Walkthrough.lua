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

local function Say(text) if print then AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end end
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
    if not self.index or self.indexRevision~=Engine.registryRevision then
        self.indexRevision=Engine.registryRevision; self.index={}
        for _,g in pairs(Engine:GetAllGuides()) do if g.kind=="walkthrough" then self.index[#self.index+1]=g end end
        table.sort(self.index,function(a,b) return a.id<b.id end)
    end
    -- A second walkthrough of the same dungeon you picked yourself (such as the
    -- Dire Maul tribute run) stays on instead of the main one.
    local active = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if active and active.kind == "walkthrough" and instanceId and tonumber(active.instanceId) == instanceId and FactionFits(active) then
        return active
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

local function pointsToEntrance(step, entrance)
    return step and step.optional and step.action == "TRAVEL"
        and step.zoneMapId == entrance.zoneMapId and step.x == entrance.x and step.y == entrance.y
        and (step.coordUnit or "percent") == (entrance.coordUnit or "percent")
end

-- Being inside satisfies the approach to this dungeon, even if the client
-- cannot translate its interior map into outdoor coordinates.
function WT:ReachedEntrance(guide, step, index)
    if not guide or guide.kind ~= "walkthrough" then return false end
    -- Any optional walk (the entrance too) is behind you once a later boss is down.
    if WT.TravelPassed(guide, step, index, (self:Killed(guide))) then return true end
    local entrance = guide.entrance
    if not entrance or not entrance.zoneMapId or not entrance.x or not entrance.y
        or not pointsToEntrance(step, entrance) then return false end
    -- A later instruction at the same spot might ask the player to go back outside.
    for i = 1, index - 1 do
        if pointsToEntrance(guide.steps[i], entrance) then return false end
    end
    local inside, instanceId, mapId = self:CurrentInstance()
    if not inside then return false end
    if instanceId and instanceId > 0 and guide.instanceId then
        return instanceId == tonumber(guide.instanceId)
    end
    return mapId ~= nil and self:FindFor(nil, mapId) == guide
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
        if Engine.DungeonSync then Engine.DungeonSync:ForgetReports() end
        if Engine.ConnectedTrip and Engine.ConnectedTrip.boss then Engine.ConnectedTrip.boss:Clear() end
        return true
    end
    return false
end

local function positiveId(value)
    local n = tonumber(Engine.Plain(value))
    if n and n > 0 and n < math.huge and n % 1 == 0 then return n end
end

function WT:BossForEncounter(guide, encounterId)
    local id = positiveId(encounterId)
    if not id or not guide then return end
    for i, boss in ipairs(guide.bosses or {}) do
        if id == tonumber(boss.encounterId) then return i end
        for _, alternate in ipairs(boss.alternateEncounterIds or {}) do
            if id == tonumber(alternate) then return i end
        end
    end
end

function WT:BossDown(guide, encounterId, name, npcId)
    if not guide or type(guide.bosses) ~= "table" then return end
    local encounter, npc = positiveId(encounterId), positiveId(npcId)
    local encounterIndex = self:BossForEncounter(guide, encounter)
    local index = encounterIndex
    name = Engine.Plain(name)
    if npc then
        for i, boss in ipairs(guide.bosses) do
            if npc == tonumber(boss.npcId) then
                if index and i ~= index then return end
                index = i
                break
            end
        end
    end
    if not index and type(name) == "string" then
        for i, boss in ipairs(guide.bosses) do
            if (type(boss.name) == "string" and boss.name:lower() == name:lower())
                or (type(boss.encounterName) == "string" and boss.encounterName:lower() == name:lower()) then
                index = i; break
            end
        end
    end
    local boss = guide.bosses[index]
    if not boss or (npc and boss.npcId and npc ~= tonumber(boss.npcId)) then return end
    if encounter and boss.encounterId and encounterIndex ~= index then return end
    local run = self:Run(guide)
    run.localKills = run.localKills or {}
    run.localKills[index] = true
    if guide.purpose=="raid_walkthrough" and Engine.JourneyGoals and Engine.JourneyGoals.raids then
        Engine.JourneyGoals.raids:LocalKill(guide,index)
    end
    if run.killed[index] then return index end
    run.killed[index], run.at, run.last = true, Now(), index
    local count = 0
    for i = 1, #guide.bosses do if run.killed[i] then count = count + 1 end end
    Say((L["boss down: %s (%d of %d)."]):format(boss.name or "?", count, #guide.bosses))
    Engine:FireEvent("WALKTHROUGH_BOSS_DOWN", guide, index)
    local step, idx, active = Engine:GetActiveStep()
    if active == guide then
        Engine:FireEvent("STEP_CHANGED", guide, step, idx)
        -- A later boss also passes earlier boss steps and the walk there.
        if step then Engine:EvaluateProgress() end
    end
    return index
end

function WT:IsKilled(guide, i)
    local run = Runs()[guide.id]
    return run and run.killed[i] == true or false
end

---------------------------------------------------------------------------
-- Boss order and wings
--
-- A BOSS step (bossIndex) counts as done once its boss, or a later boss of
-- the same wing, is down this run: you went past it. An optional TRAVEL
-- step is passed once a boss after it is down. Steps with wing = "Library"
-- (a part of the dungeon with its own door) are passed while you're in
-- another wing. Which wing you're in comes from your map or area: the
-- guide's wings = { Library = { mapIds = { ... }, subzones = { ... } } }, or
-- the dungeon's floor routes (AetherGuide.DungeonFloors, whose route names
-- carry the wing's name); failing that, from the wing of the last boss you
-- killed. When it isn't known, nothing is passed.
---------------------------------------------------------------------------
local function sameWing(a, b) return a == nil or b == nil or a == b end

local wingCache = setmetatable({}, { __mode = "k" })

-- Each boss's wing: { [bossIndex] = "Library" }, from boss.wing or the
-- boss's BOSS step. Pure.
function WT.BossWings(guide)
    if type(guide) ~= "table" then return {} end
    local c = wingCache[guide]
    if c and c.steps == guide.steps and c.n == #(guide.steps or {}) and c.bosses == guide.bosses then return c.wings end
    local out = {}
    for i, b in ipairs(type(guide.bosses) == "table" and guide.bosses or {}) do
        if type(b) == "table" and type(b.wing) == "string" then out[i] = b.wing end
    end
    for _, s in ipairs(type(guide.steps) == "table" and guide.steps or {}) do
        local b = type(s) == "table" and s.action == "BOSS" and tonumber(s.bossIndex)
        if b and type(s.wing) == "string" and not out[b] then out[b] = s.wing end
    end
    wingCache[guide] = { steps = guide.steps, n = #(guide.steps or {}), bosses = guide.bosses, wings = out }
    return out
end

-- Is this BOSS step done, given the bosses killed ({ [i] = true })? Pure.
function WT.BossStepDone(guide, step, killed)
    local index = type(step) == "table" and tonumber(step.bossIndex)
    if not index or type(killed) ~= "table" then return false end
    if killed[index] == true then return true end
    local wings = WT.BossWings(guide)
    local own = step.wing or wings[index]
    for j, down in pairs(killed) do
        if down == true and type(j) == "number" and j > index and sameWing(own, wings[j]) then return true end
    end
    return false
end

-- Is this optional TRAVEL step (at idx) behind you: a boss after it down? Pure.
function WT.TravelPassed(guide, step, idx, killed)
    if type(step) ~= "table" or step.action ~= "TRAVEL" or not step.optional or type(killed) ~= "table"
        or type(guide) ~= "table" or type(guide.steps) ~= "table" then return false end
    idx = tonumber(idx)
    if not idx then return false end
    local wings = WT.BossWings(guide)
    for i = idx + 1, #guide.steps do
        local s = guide.steps[i]
        local b = type(s) == "table" and s.action == "BOSS" and tonumber(s.bossIndex)
        if b and killed[b] == true and sameWing(step.wing, s.wing or wings[b]) then return true end
    end
    return false
end

-- The wing names a guide uses. Pure.
function WT.WingNames(guide)
    local names, seen = {}, {}
    local function add(w) if type(w) == "string" and w ~= "" and not seen[w] then seen[w] = true; names[#names + 1] = w end end
    for _, w in pairs(WT.BossWings(guide)) do add(w) end
    for _, s in ipairs(type(guide) == "table" and type(guide.steps) == "table" and guide.steps or {}) do
        if type(s) == "table" then add(s.wing) end
    end
    table.sort(names)
    return names
end

-- Where each wing is: { byMap = { [mapId] = wing }, byArea = { [area, lower case] = wing } }.
-- A map or area two wings share is left out. floors: the dungeon's floor
-- routes ({ { name, floors = { { id, name } } } }), or nil. Pure.
function WT.WingPlaces(guide, floors)
    local byMap, byArea = {}, {}
    local function put(t, key, wing)
        if key == nil or key == "" then return end
        if t[key] == nil then t[key] = wing elseif t[key] ~= wing then t[key] = false end
    end
    local function area(name) return type(name) == "string" and name:lower() or nil end
    local explicit = type(guide) == "table" and type(guide.wings) == "table" and guide.wings or {}
    for k, v in pairs(explicit) do
        local wing = type(k) == "string" and k or (type(v) == "table" and v.name)
        if type(wing) == "string" and type(v) == "table" then
            for _, m in ipairs(type(v.mapIds) == "table" and v.mapIds or {}) do put(byMap, tonumber(m), wing) end
            for _, a in ipairs(type(v.subzones) == "table" and v.subzones or {}) do put(byArea, area(a), wing) end
        end
    end
    local names = WT.WingNames(guide)
    for _, route in ipairs(type(floors) == "table" and floors or {}) do
        local rname = type(route) == "table" and area(route.name)
        local wing
        for _, w in ipairs(names) do
            if rname and rname:find(w:lower(), 1, true) then
                if wing then wing = false break end -- names two wings: no use
                wing = w
            end
        end
        if wing then
            for _, f in ipairs(type(route.floors) == "table" and route.floors or {}) do
                if type(f) == "table" then put(byMap, tonumber(f.id), wing); put(byArea, area(f.name), wing) end
            end
        end
    end
    for k, v in pairs(byMap) do if v == false then byMap[k] = nil end end
    for k, v in pairs(byArea) do if v == false then byArea[k] = nil end end
    return { byMap = byMap, byArea = byArea }
end

-- The wing you're in, from your map, then your area, then your kills
-- (the last boss you killed, or the one wing all your kills are in). Pure.
function WT.PickWing(guide, places, mapId, area, killed, last)
    places = places or {}
    local w = mapId and places.byMap and places.byMap[tonumber(mapId)]
    if w then return w end
    w = type(area) == "string" and area ~= "" and places.byArea and places.byArea[area:lower()]
    if w then return w end
    if type(killed) ~= "table" then return nil end
    local wings = WT.BossWings(guide)
    if last and killed[last] == true and wings[last] then return wings[last] end
    local found
    for i, down in pairs(killed) do
        if down == true and wings[i] then
            if found and found ~= wings[i] then return nil end
            found = wings[i]
        end
    end
    return found
end

function WT:Killed(guide)
    local run = Runs()[guide.id]
    return run and run.killed or {}, run and run.last
end

-- The wing you're in now, while inside this walkthrough's dungeon; nil when
-- it isn't known (or the guide has no wings).
function WT:CurrentWing(guide)
    if type(guide) ~= "table" or guide.kind ~= "walkthrough" or #WT.WingNames(guide) == 0 then return nil end
    local inside, instanceId, mapId = self:CurrentInstance()
    if not inside or self:FindFor(instanceId, mapId) ~= guide then return nil end
    local floors = Engine.DungeonFloors and Engine.DungeonFloors[tonumber(guide.instanceId)]
    local places = WT.WingPlaces(guide, floors)
    local area = GetSubZoneText and Engine.Plain(GetSubZoneText())
    if (type(area) ~= "string" or area == "") and GetMinimapZoneText then area = Engine.Plain(GetMinimapZoneText()) end
    local killed, last = self:Killed(guide)
    return WT.PickWing(guide, places, tonumber(Engine.Plain(mapId)), area, killed, last)
end

function WT:StepDone(guide, step)
    return WT.BossStepDone(guide, step, (self:Killed(guide)))
end

-- Does this step belong to the guide? (Step conditions get only the step.)
local owned = setmetatable({}, { __mode = "k" })
local function Owns(guide, step)
    local set = owned[guide]
    if not set or set.steps ~= guide.steps or set.n ~= #guide.steps then
        set = { steps = guide.steps, n = #guide.steps, has = {} }
        for _, s in ipairs(guide.steps) do set.has[s] = true end
        owned[guide] = set
    end
    return set.has[step] == true
end

-- Steps for another wing than the one you're in are passed.
Engine:RegisterStepCondition("wing", function(wing, step)
    local g = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if type(g) ~= "table" or g.kind ~= "walkthrough" or type(g.steps) ~= "table" or not Owns(g, step) then return true end
    local current = WT:CurrentWing(g)
    return current == nil or current == wing
end)

---------------------------------------------------------------------------
-- Out of steps, still inside: clear the dungeon
--
-- A walkthrough's steps are quest steps, and the ones for quests you don't
-- have are passed (Core.lua). When none are left while you're still in its
-- dungeon with bosses alive, it doesn't finish: a "clear the dungeon" step
-- names the next boss, with the boss list and tips under it. It finishes when
-- every boss is down, when you Skip or Next it, or when you leave (back to
-- your route if you came from one, without marking the walkthrough done).
-- Picking up one of its quests goes back to that quest's step.
---------------------------------------------------------------------------
local function Holds(create)
    local cdb = AetherGuideCharDB
    if not cdb then return nil end
    if create then cdb.walkthroughHold = cdb.walkthroughHold or {} end
    return cdb.walkthroughHold
end

function WT:AllDown(guide)
    if type(guide.bosses) ~= "table" or #guide.bosses == 0 then return true end
    for i = 1, #guide.bosses do
        if not self:IsKilled(guide, i) then return false end
    end
    return true
end

-- Are you inside this walkthrough's dungeon?
function WT:IsInside(guide)
    local inside, instanceId, mapId = self:CurrentInstance()
    return inside and self:FindFor(instanceId, mapId) == guide or false
end

function WT:IsHeld(guide)
    local holds = Holds()
    return type(guide) == "table" and guide.kind == "walkthrough" and holds ~= nil and holds[guide.id] == true
end

-- Every boss of the wing you're in is down (false when the wing isn't known).
function WT:WingDown(guide)
    local wing = self:CurrentWing(guide)
    if not wing then return false end
    local wings = WT.BossWings(guide)
    for i = 1, #(guide.bosses or {}) do
        if (wings[i] == nil or wings[i] == wing) and not self:IsKilled(guide, i) then return false end
    end
    return true
end

function WT:HoldOver(guide)
    if self:AllDown(guide) or self:WingDown(guide) then return true end
    if self:IsInside(guide) then return false end
    -- Left, with a route to go back to: Check() takes you back without finishing it.
    local r = AetherGuideCharDB and AetherGuideCharDB.walkthroughReturn
    return not (r and r.walkthrough == guide.id)
end

-- Called when the active walkthrough has no step left: hold it if you're inside
-- with bosses left. True when held.
function WT:Hold(guide)
    if type(guide) ~= "table" or guide.kind ~= "walkthrough" or self:HoldOver(guide) then return false end
    Holds(true)[guide.id] = true
    local step, idx = Engine:GetActiveStep()
    Engine:SetWaypoint(step)
    Engine:FireEvent("STEP_CHANGED", guide, step, idx)
    return true
end

function WT:Release(guide)
    local holds = Holds()
    if holds and type(guide) == "table" then holds[guide.id] = nil end
end

-- Leaving the dungeon ends every hold; the walkthrough you're still on finishes.
function WT:EndHolds()
    local holds = Holds()
    if not holds then return end
    local active = Engine:GetActiveGuide()
    for id in pairs(holds) do
        holds[id] = nil
        if active and active.id == id then Engine:FinishGuide(active) end
    end
end

local clearCache = {}
function WT:ClearStep(guide)
    local next
    local wing, wings = self:CurrentWing(guide), WT.BossWings(guide)
    for i = 1, #(guide.bosses or {}) do
        if not self:IsKilled(guide, i) and (not wing or wings[i] == nil or wings[i] == wing) then next = i break end
    end
    next = next or #(guide.bosses or {})
    local boss = guide.bosses and guide.bosses[next]
    if not boss then return nil end
    local key = guide.id .. ":" .. next
    if clearCache[key] then return clearCache[key] end
    local name = boss.name or "?"
    local note = boss.where and (L["No more quest steps here. Clear the dungeon: next is %s, %s."]):format(name, L[boss.where])
        or (L["No more quest steps here. Clear the dungeon: next is %s."]):format(name)
    local step = { action = "BOSS", bossIndex = next, walkthroughClear = true, gameWaypoint = true,
        zoneMapId = type(guide.mapIds) == "table" and guide.mapIds[1] or nil, dungeon = guide.dungeon, note = note }
    AetherGuide.BoundedSet(clearCache, key, step, 256)
    return step
end

---------------------------------------------------------------------------
-- Lines under the step: bosses left, and the tips
---------------------------------------------------------------------------
local function TipText(t) return type(t) == "table" and t.text or t end

function WT:BossLine(guide)
    if type(guide.bosses) ~= "table" or #guide.bosses == 0 then return nil end
    local left, done, total = {}, 0, 0
    -- In a dungeon with wings, only the wing you're in.
    local wing, wings = self:CurrentWing(guide), WT.BossWings(guide)
    for i, b in ipairs(guide.bosses) do
        if not wing or wings[i] == nil or wings[i] == wing then
            total = total + 1
            if self:IsKilled(guide, i) then done = done + 1 else left[#left + 1] = b.name or "?" end
        end
    end
    if #left == 0 then
        return (AetherGuide:ThemeText(L["|cff66ff99Bosses:|r all %d down."])):format(total)
    end
    local shown = {}
    for i = 1, math.min(#left, self.BOSSES_SHOWN) do shown[i] = left[i] end
    local more = #left > #shown and (L[" (+%d more)"]):format(#left - #shown) or ""
    local count = done > 0 and (L[", %d of %d down"]):format(done, total) or ""
    return (AetherGuide:ThemeText(L["|cffffd966Bosses left:|r %s%s%s."])):format(table.concat(shown, guide.encounterRoster and ", " or " > "), more, count)
end

-- Tips show on the walkthrough's first step and at the entrance, leaving out
-- any the step's own warning already gives (it's shown once, by Danger.lua).
function WT:TipLines(guide, step, idx)
    if type(guide.tips) ~= "table" or #guide.tips == 0 then return nil end
    local first = Engine:FindApplicableStep(guide, 1, 1)
    if not (idx == first or step.action == "TRAVEL" or step.walkthroughClear) then return nil end
    local warn = Engine.GetStepWarning and Engine:GetStepWarning(step) or step.warn
    local out = {}
    for _, t in ipairs(guide.tips) do
        local text = TipText(t)
        if type(text) == "string" and text ~= "" and not (warn and warn:find(text, 1, true))
            and (not Engine.RaidTactics or Engine.RaidTactics:TipFits(t)) then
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

-- The saved visit survives a UI reload. Only a new visit gets to apply the
-- completed/expired run policy; encounter and zone events may repeat inside.
local function beginVisit(guide)
    local db = AetherGuideCharDB
    if not db or db.walkthroughVisit == guide.id then return end
    -- A new run starts the walkthrough over; so does coming back to a run with bosses
    -- left after it finished (you left without a route to go back to).
    if (WT:MaybeNewRun(guide) or not WT:AllDown(guide) and Engine.Repeatable and Engine.Repeatable:IsFinished(guide))
        and Engine.Repeatable then
        Engine.Repeatable:Reset(guide)
        WT:Release(guide)
    end
    WT:Run(guide)
    db.walkthroughVisit = guide.id
    pendingEnter = true
end

function WT:Open(guide)
    local cdb = AetherGuideCharDB
    if not cdb then return end
    beginVisit(guide)
    pendingEnter = false
    local active = Engine:GetActiveGuide()
    if active and active.id == guide.id then
        Engine:SelectGuide(guide.id)
        return
    end
    -- Remember your route (not another walkthrough) to come back to.
    if active and Engine:IsRouteGuide(active) then
        cdb.walkthroughReturn = { guideId = active.id, walkthrough = guide.id }
    elseif cdb.walkthroughReturn then
        cdb.walkthroughReturn.walkthrough = guide.id
    end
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
    local active = Engine:GetActiveGuide()
    -- Only if you're still on the walkthrough: a route you picked yourself stays.
    local activeId = active and active.id or cdb.activeGuideId
    if activeId and activeId ~= r.walkthrough then
        cdb.walkthroughReturn = nil
        return false
    end
    if not Engine:SelectGuide(r.guideId) then return false end
    cdb.walkthroughReturn = nil
    local g = Engine:GetGuide(r.guideId)
    Say((L["back to %s."]):format(g and g.title or r.guideId))
    return true
end

function WT:Check()
    local inside, instanceId, mapId = self:CurrentInstance()
    local combat = InCombatLockdown and InCombatLockdown()
    if inside and not combat and Engine.LoadAdaptivePack then Engine:LoadAdaptivePack("AetherGuide_DungeonsAndClasses") end
    -- Raid walkthroughs are in the Endgame pack (RaidTactics.lua).
    if inside and not combat and Engine.RaidTactics then Engine.RaidTactics:LoadForRaid() end
    local guide = inside and self:FindFor(instanceId, mapId) or nil
    self:WatchKills(guide ~= nil)
    local db = AetherGuideCharDB
    if not db then return end
    if not inside then
        db.walkthroughVisit = nil
        pendingEnter = false
        local back = self:Return()
        self:EndHolds()
        return back
    end
    if not guide then
        local previous = db.walkthroughVisit and Engine:GetGuide(db.walkthroughVisit)
        if previous and instanceId and instanceId > 0 and tonumber(previous.instanceId) ~= instanceId then
            db.walkthroughVisit = nil
            pendingEnter = false
        end
        if combat then pendingEnter = true end
        return
    end
    beginVisit(guide)
    local trip=Engine.ConnectedTrip
    if trip and trip.recovery and trip.recovery:Held() then pendingEnter=false;return end
    if combat or not pendingEnter then return end
    pendingEnter = false
    local active = Engine:GetActiveGuide()
    if (active and active.id == guide.id) or Engine:GetSetting("walkthroughSwitch") ~= false then
        self:Open(guide)
    elseif Engine.ShowRouteNotice then
        Engine:ShowRouteNotice({
            id = "walkthrough",
            text = (L["There's a walkthrough for %s."]):format(guide.dungeon or guide.title),
            buttons = { { text = L["Not now"] }, { text = L["Open it"], fn = function()
                local insideNow, id, map = WT:CurrentInstance()
                if insideNow and WT:FindFor(id, map) == guide and not (InCombatLockdown and InCombatLockdown()) then WT:Open(guide) end
            end } },
        })
    end
end

---------------------------------------------------------------------------
-- Boss kills: ENCOUNTER_END where the client has it, and a creature dying
-- (combat log) for bosses with an NPC ID. The combat log is only watched
-- inside a dungeon that has a walkthrough.
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("Walkthrough")
WT.frame = events
local watching = false
local dungeonEvents = {"COMBAT_LOG_EVENT_UNFILTERED", "LOOT_OPENED", "ENCOUNTER_LOOT_RECEIVED", "ENCOUNTER_END"}
local registered = {}
function WT:WatchKills(on)
    if on == watching then return end
    watching = on
    for _, event in ipairs(dungeonEvents) do
        if on then
            registered[event] = AetherGuide.SafeRegister(events, event)
        elseif registered[event] and events.UnregisterEvent then
            events:UnregisterEvent(event)
            registered[event] = nil
        end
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

local function InstanceWalkthrough()
    local inside, id, map = WT:CurrentInstance()
    local guide = inside and WT:FindFor(id, map) or nil
    if guide then beginVisit(guide) end
    return guide
end

local function ActiveWalkthrough()
    local g = Engine:GetActiveGuide()
    return g and g.kind == "walkthrough" and g or nil
end

AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
AetherGuide.SafeRegister(events, "PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", Engine:Guard("walkthrough", function(_, event, ...)
    if event == "LOOT_OPENED" then
        if Engine.DungeonLoot then Engine.DungeonLoot:Capture() end
    elseif event == "ENCOUNTER_LOOT_RECEIVED" then
        local encounter, item, _, quantity = ...
        local guide = InstanceWalkthrough()
        if guide and Engine.DungeonLoot then Engine.DungeonLoot:CaptureEncounter(guide, encounter, item, quantity) end
    elseif event == "ENCOUNTER_END" then
        local encounterId, name, _, _, success = ...
        local g = Engine.Plain(success) == 1 and InstanceWalkthrough()
        local b=Engine.ConnectedTrip and Engine.ConnectedTrip.boss
        if not g then
            if b then b:Clear() end
        elseif b then b:Signal(g,encounterId,Engine.Plain(name),nil)
        else WT:BossDown(g, encounterId, name, nil) end
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if not CombatLogGetCurrentEventInfo then return end
        local _, sub, _, _, _, _, _, destGUID, destName = CombatLogGetCurrentEventInfo()
        if sub ~= "UNIT_DIED" then return end
        local npcId = NpcIdFromGUID(Engine.Plain(destGUID))
        local g = npcId and InstanceWalkthrough()
        if g and npcId then
            local b=Engine.ConnectedTrip and Engine.ConnectedTrip.boss
            if b then b:Signal(g,nil,nil,npcId) else WT:BossDown(g,nil,nil,npcId) end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingEnter or (AetherGuideCharDB and AetherGuideCharDB.walkthroughReturn and not WT:CurrentInstance()) then WT:Check() end
    else
        local db = AetherGuideCharDB
        if db and db.walkthroughVisit then
            local initialLogin = event == "PLAYER_ENTERING_WORLD" and ...
            local run = Runs()[db.walkthroughVisit]
            if (IsInInstance and IsInInstance() == false)
                or (initialLogin and run and Now() - (run.at or 0) > WT.NEW_RUN_AFTER) then
                db.walkthroughVisit = nil
            end
        end
        -- The instance details settle a moment after the loading screen.
        if C_Timer and C_Timer.After then
            C_Timer.After(1, Engine:Guard("walkthrough", function() WT:Check() end))
        else
            WT:Check()
        end
    end
end))

-- Moving into another wing (a new map or area inside) changes which steps
-- are passed.
local function WingMoved()
    local g = ActiveWalkthrough()
    if not g or #WT.WingNames(g) == 0 then return end
    local wing = WT:CurrentWing(g)
    if wing == WT.lastWing then return end
    WT.lastWing = wing
    if Engine.RequestProgressEvaluation then Engine:RequestProgressEvaluation() else Engine:EvaluateProgress() end
    local step, idx = Engine:GetActiveStep()
    Engine:FireEvent("STEP_CHANGED", g, step, idx)
end
Engine:OnGameEvent("ZONE_CHANGED", "WalkthroughWing", Engine:Guard("walkthrough wing", WingMoved))
Engine:OnGameEvent("ZONE_CHANGED_INDOORS", "WalkthroughWing", Engine:Guard("walkthrough wing", WingMoved))
Engine:OnGameEvent("ZONE_CHANGED_NEW_AREA", "WalkthroughWing", Engine:Guard("walkthrough wing", WingMoved))

---------------------------------------------------------------------------
-- Walkthrough landmarks
---------------------------------------------------------------------------
local ragefire = {
    [11517] = "Start in the trogg cave and look for Oggleflint.",
    [11520] = "Continue to the central lava chamber for Taragaman.",
    [11518] = "Follow the cultist tunnels to Jergosh's chamber.",
    [11519] = "From Jergosh's chamber, take the ramp up to Bazzalan.",
}

function WT:RouteRows(rows, guide)
    rows[#rows + 1] = {text = guide.title}
    Engine:AddDungeonFloorRows(rows, guide)
    if guide.encounterRoster then rows[#rows + 1] = {text = L["Encounters in the client database; optional encounters may be listed."]} end
    local inside, instanceId, map = self:CurrentInstance()
    if inside and self:FindFor(instanceId, map) == guide then
        local room = GetSubZoneText and Engine.Plain(GetSubZoneText())
        if type(room) == "string" and room ~= "" then
            rows[#rows + 1] = {text = L["Current area: %s"]:format(room)}
        end
        for _, id in ipairs(guide.mapIds or {}) do
            if map == id then
                local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
                rows[#rows + 1] = {text = L["Current map: %s"]:format(info and info.name or tostring(id))}
                break
            end
        end
    end
    for i, boss in ipairs(guide.bosses or {}) do
        local direction = (guide.instanceId == 389 and ragefire[boss.npcId]) or boss.where
        local name = boss.name or "?"
        if boss.encounterName then name = name .. " (" .. boss.encounterName .. ")" end
        local mark = self:IsKilled(guide, i) and L["|cff66ff99(down)|r "] or ""
        rows[#rows + 1] = {text = ("%d. %s%s"):format(i, mark, name)}
        if direction then rows[#rows + 1] = {text = L[direction]} end
    end
    local addons = Engine.AddOns or C_AddOns
    if addons and addons.IsAddOnLoaded and addons.IsAddOnLoaded("ForeverDungeonRoutes") then
        rows[#rows + 1] = {text = L["Open the Forever Dungeon Routes map with /fdr."]}
    end
end

Engine:RegisterSlash("dungeonroute", function() Engine.Adaptive:Open("dungeonroute") end,
    "show walkthrough landmarks and the current dungeon area")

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
        if Engine.DungeonSync then Engine.DungeonSync:ForgetReports() end
        if Engine.ConnectedTrip and Engine.ConnectedTrip.boss then Engine.ConnectedTrip.boss:Clear() end
        Say((L["boss list for %s cleared."]):format(g.dungeon or g.title))
        local step, idx = Engine:GetActiveStep()
        Engine:FireEvent("STEP_CHANGED", g, step, idx)
        return
    end
    local heading = g.encounterRoster and L["%s encounter roster:"] or L["%s bosses, in the usual order:"]
    Say(heading:format(g.dungeon or g.title))
    for i, b in ipairs(g.bosses or {}) do
        local mark = WT:IsKilled(g, i) and AetherGuide:ThemeText(L["|cff66ff99(down)|r "]) or ""
        AetherGuide.Out(("  %d. %s%s%s"):format(i, mark, b.name or "?", b.where and (" - " .. b.where) or ""))
    end
    for _, t in ipairs(g.tips or {}) do
        local text = TipText(t)
        if type(text) == "string" then AetherGuide.Out("  " .. AetherGuide:ThemeText(L["|cff99ccffTip:|r "]) .. text) end
    end
end, "the dungeon's bosses and tips; /ag bosses reset starts the list over")
