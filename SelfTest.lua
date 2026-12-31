-- AetherGuide/SelfTest.lua
-- In-game test runs (5.0 #148): /ag selftest runs safe, read-only checks
-- inside the game and says pass or fail for each one. Use it after an
-- update, or when something seems wrong, before sending a bug report.
--
--   /ag selftest                 every area
--   /ag selftest core            saved data, game functions, settings, data modules
--   /ag selftest questing        guides load, step checks on your guide
--   /ag selftest map             position, waypoint, map pins, arrow
--   /ag selftest dungeons        dungeon data and walkthroughs
--   /ag selftest professions     profession data, the open profession window
--
-- Nothing here changes your progress: no step is skipped, finished or picked,
-- no guide is chosen and no waypoint is set. The last check of every run
-- makes sure of it (your guide, step and progress are the same as before).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local ST = {}
E.SelfTest = ST

-- A check returns true (pass), false (fail) or nil (skipped), then a detail.
local PASS, FAIL, SKIP = "pass", "fail", "skip"

local function count(t)
    local n = 0
    for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
    return n
end

-- Run checks. Each is { name = text, fn = function() return ok, detail end }.
-- An error in a check is a fail with the error as its detail. Pure apart
-- from the checks themselves.
function ST.Run(checks)
    local results, totals = {}, { pass = 0, fail = 0, skip = 0 }
    for _, c in ipairs(checks) do
        local ok, res, detail = pcall(c.fn)
        local state
        if not ok then state, detail = FAIL, tostring(res)
        elseif res == true then state = PASS
        elseif res == false then state = FAIL
        else state = SKIP end
        totals[state] = totals[state] + 1
        results[#results + 1] = { name = c.name, state = state, detail = detail }
    end
    return results, totals
end

-- One line per result.
function ST.Line(r)
    local tag = (r.state == PASS and "|cff66ff66" .. L["pass"])
        or (r.state == FAIL and "|cffff5555" .. L["FAIL"]) or ("|cff999999" .. L["skip"])
    local text = "  " .. tag .. "|r  " .. tostring(r.name)
    if r.detail and r.detail ~= "" and r.state ~= PASS then text = text .. ": " .. tostring(r.detail) end
    return text
end

function ST.Summary(t)
    return (L["%d passed, %d failed, %d skipped."]):format(t.pass, t.fail, t.skip)
end

-- Only compare state the diagnostic must never touch. Canonical, typed
-- encoding catches nested and numeric-key edits. Do not print or save it.
-- Unknown shapes, cycles and excessive work leave this check unverified.
local charKeys="activeGuideId stepIndex paused owner levelingPlan guideProgress skippedSteps skipGroups choiceProgress routeChoices pathProgress journeyCheckpoint connectedTrip tripRunNote craftProjects craftReserves tripSavings tripFunds journeyGoals longPlans"
local accountKeys="autoPickReward rewardConsent autoRepair partyQuestShare groupAdventureShare groupShareQuests groupShareMaterials groupShareCollections groupShareOffers duoSyncShare dungeonGroupSync keyPreset"
function ST.ProgressKey(cdb,db)
    if type(cdb)~="table" then return "" end
    local seen,left,bytes={},8192,262144
    local function encode(v,depth)
        if left<=0 or depth>20 or bytes<0 then return end
        left=left-1
        if type(v)~="table" then
            local s=tostring(v)
            bytes=bytes-#s
            if bytes<0 then return end
            return type(v)..#s.."/"..s
        end
        if seen[v] then return end
        seen[v]=true
        local rows={}
        for k,x in pairs(v) do
            local a,b=encode(k,depth+1),encode(x,depth+1)
            if not a or not b then return end
            rows[#rows+1]=a..b
        end
        table.sort(rows)
        seen[v]=nil
        return "{"..table.concat(rows).."}"
    end
    local state={}
    for k in charKeys:gmatch("%S+") do state[k]=cdb[k] end
    if type(db)=="table" then
        for k in accountKeys:gmatch("%S+") do state[k]=db[k] end
    end
    return encode(state,0)
end

-- Names (like "C_Map.SetUserWaypoint") that aren't there. Pure on env.
function ST.Missing(names, env)
    env = env or _G
    local out = {}
    for _, name in ipairs(names) do
        local v = env
        for part in name:gmatch("[^.]+") do v = type(v) == "table" and v[part] or nil end
        if v == nil then out[#out + 1] = name end
    end
    return out
end

local function active()
    local step, idx, guide = E:GetActiveStep()
    if not guide then guide = E:GetActiveGuide() end
    return step, idx, guide
end

---------------------------------------------------------------------------
-- The checks, by area.
---------------------------------------------------------------------------
ST.AREAS = {}
local function Area(id, label, checks)
    ST.AREAS[#ST.AREAS + 1] = { id = id, label = label, checks = checks }
end

Area("core", L["Core"], {
    { name = L["Saved data can be read"], fn = function()
        if type(AetherGuideDB) ~= "table" then return false, L["account data is missing"] end
        if type(AetherGuideCharDB) ~= "table" then return false, L["character data is missing"] end
        return true
    end },
    { name = L["The game functions AetherGuide needs are there"], fn = function()
        local miss = ST.Missing({ "CreateFrame", "GetTime", "UnitLevel", "UnitFactionGroup", "C_Map.GetBestMapForUnit",
            "C_Map.GetPlayerMapPosition", "C_Map.GetWorldPosFromMapPos" })
        if #miss > 0 then return false, table.concat(miss, ", ") end
        if not (GetQuestLogTitle or (C_QuestLog and C_QuestLog.GetInfo)) then return false, "GetQuestLogTitle" end
        return true
    end },
    { name = L["Every setting has a valid value"], fn = function()
        local bad = {}
        for _, def in ipairs(E.settingDefs or {}) do
            local v = AetherGuideDB and AetherGuideDB[def.key]
            if v ~= nil and E.SettingValueOK and not E:SettingValueOK(def, v) then bad[#bad + 1] = def.key end
        end
        if #bad > 0 then return false, table.concat(bad, ", ") end
        return true
    end },
    { name = L["Data modules loaded without errors"], fn = function()
        if not E.ModuleHealth then return nil, L["not in this version"] end
        local bad = {}
        for _, m in ipairs(E:ModuleHealth()) do
            if m.error then bad[#bad + 1] = tostring(m.name) end
        end
        if #bad > 0 then return false, table.concat(bad, ", ") end
        return true
    end },
})

Area("questing", L["Questing"], {
    { name = L["Guides are loaded"], fn = function()
        local n = count(E:GetAllGuides())
        if n == 0 then return false, L["no guides found"] end
        return true, n
    end },
    { name = L["Every guide's steps can be read"], fn = function()
        local bad = {}
        for id, g in pairs(E:GetAllGuides() or {}) do
            local ok = type(g.steps) == "table"
            if ok then
                for _, s in ipairs(g.steps) do
                    if type(s) ~= "table" or type(s.action) ~= "string" then ok = false; break end
                end
            end
            if not ok then bad[#bad + 1] = tostring(id) end
        end
        if #bad > 0 then table.sort(bad); return false, table.concat(bad, ", ", 1, math.min(#bad, 5)) end
        return true
    end },
    { name = L["You're following a guide"], fn = function()
        local _, _, guide = active()
        if not guide then return nil, L["pick a guide to check it"] end
        return true
    end },
    { name = L["Step checks run on your guide"], fn = function()
        local _, _, guide = active()
        if not guide then return nil, L["pick a guide to check it"] end
        local checks = E.StepChecks or {}
        local done = checks.IsStepComplete
        local errors = 0
        for idx, step in ipairs(guide.steps or {}) do
            if not pcall(E.IsStepApplicable, E, step) then errors = errors + 1 end
            if done and not pcall(done, step, idx, guide) then errors = errors + 1 end
        end
        if errors > 0 then return false, (L["%d steps gave an error"]):format(errors) end
        return true
    end },
    { name = L["Your step has a place on the map"], fn = function()
        local step = active()
        if not step then return nil, L["pick a guide to check it"] end
        if not (step.zoneMapId or step.gameWaypoint) then return nil, L["this step has no place"] end
        if not E:GetStepPoint(step) then return false, L["the step's place can't be read"] end
        return true
    end },
})

Area("map", L["Map and arrow"], {
    { name = L["The game knows where you are"], fn = function()
        local map = C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
        if not map then return false, L["no map for your position"] end
        if not E:GetPlayerWorldPos() then return nil, L["no position here (an instance or a city without a map)"] end
        return true
    end },
    { name = L["A waypoint can be set"], fn = function()
        local miss = ST.Missing({ "C_Map.CanSetUserWaypointOnMap", "C_Map.SetUserWaypoint", "UiMapPoint.CreateFromCoordinates" })
        if #miss > 0 then return false, table.concat(miss, ", ") end
        local step = active()
        local map = step and E:GetStepPoint(step)
        if not map then return nil, L["your step has no place"] end
        if not C_Map.CanSetUserWaypointOnMap(map) then return false, (L["the game doesn't allow one on map %s"]):format(tostring(map)) end
        return true
    end },
    { name = L["Map pins can be drawn"], fn = function()
        if not E.RefreshWorldMapPins then return false, L["map pins aren't loaded"] end
        if not WorldMapFrame then return false, "WorldMapFrame" end
        if not WorldMapFrame:IsShown() then return nil, L["open the world map to check this"] end
        E:RefreshWorldMapPins()
        return true
    end },
    { name = L["The arrow can measure the distance"], fn = function()
        local step = active()
        if not step or not E:GetStepPoint(step) then return nil, L["your step has no place"] end
        if not E:GetPlayerWorldPos() then return nil, L["no position here (an instance or a city without a map)"] end
        local d = E:GetDistanceToStep(step)
        if type(d) ~= "number" then return nil, L["your step is on another continent"] end
        return true
    end },
})

Area("dungeons", L["Dungeons"], {
    { name = L["Dungeon loot data is there"], fn = function()
        if not E.DungeonLoot then return false, L["not loaded"] end
        return true
    end },
    { name = L["The Dungeons and classes pack's data is there"], fn = function()
        local DD = E.DungeonData
        if not DD then return false, L["not loaded"] end
        if not DD:Extras(false) then return nil, L["the pack isn't loaded yet; any dungeon command loads it"] end
        return true
    end },
    { name = L["Dungeon walkthroughs are loaded"], fn = function()
        local DD = E.DungeonData
        if not DD then return false, L["not loaded"] end
        local n = count(DD:Walkthroughs())
        if n == 0 then return nil, L["none loaded yet"] end
        return true, n
    end },
})

Area("professions", L["Professions"], {
    { name = L["Profession helpers are loaded"], fn = function()
        if not (E.ProfData and E.RegisterProfessionData) then return false, L["not loaded"] end
        return true
    end },
    { name = L["The Professions pack's data is there"], fn = function()
        local PD = E.ProfData
        if not PD then return false, L["not loaded"] end
        if not next(PD.packs or {}) then return nil, L["the pack isn't loaded yet; any profession command loads it"] end
        return true
    end },
    { name = L["The open profession window can be read"], fn = function()
        local shown = (TradeSkillFrame and TradeSkillFrame:IsShown()) or (CraftFrame and CraftFrame:IsShown())
            or (ProfessionsFrame and ProfessionsFrame:IsShown())
        if not shown then return nil, L["open a profession window to check this"] end
        local A = E.Adaptive
        if not (A and A.CaptureRecipes) then return false, L["not loaded"] end
        local probe=setmetatable({},{__index=A})
        local recipes, why = probe:CaptureRecipes()
        if type(recipes) ~= "table" or #recipes == 0 then return false, why or L["no recipes found"] end
        return true, #recipes
    end },
})

-- The checks for an area id ("all" or nil: every area). Returns the list,
-- or nil when there's no such area.
function ST.ChecksFor(area)
    local out = {}
    for _, a in ipairs(ST.AREAS) do
        if not area or area == "" or area == "all" or a.id == area then
            for _, c in ipairs(a.checks) do out[#out + 1] = { name = a.label .. ": " .. c.name, fn = c.fn } end
        end
    end
    if #out == 0 then return nil end
    return out
end

function ST.AreaIds()
    local ids = {}
    for _, a in ipairs(ST.AREAS) do ids[#ids + 1] = a.id end
    return table.concat(ids, ", ")
end

-- Run an area and say the results in chat. Returns the totals.
function ST:Report(area)
    area = area and area:lower():match("^%s*(%S*)") or ""
    local checks = ST.ChecksFor(area)
    if not checks then
        E:Print((L["No such area. Try one of: %s."]):format(ST.AreaIds()))
        return nil
    end
    local before = ST.ProgressKey(AetherGuideCharDB,AetherGuideDB)
    checks[#checks + 1] = { name = L["Your progress didn't change"], fn = function()
        local after=ST.ProgressKey(AetherGuideCharDB,AetherGuideDB)
        if not before or not after then return nil,"State exceeds the bounded comparison. Review manually." end
        return after==before
    end }
    local results, totals = ST.Run(checks)
    E:Print(L["Self test (read-only):"])
    for _, r in ipairs(results) do AetherGuide.Out(ST.Line(r)) end
    E:Print(ST.Summary(totals))
    return totals,results
end

E:RegisterSlash("selftest", function(rest) ST:Report(rest) end,
    L["safe checks inside the game, pass or fail each (core, questing, map, dungeons, professions)"])
