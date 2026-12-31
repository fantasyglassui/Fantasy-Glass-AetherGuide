-- AetherGuide/DataRepair.lua
-- Data repair (roadmap 4.5 #94): after a crash or a bad update, saved data
-- can hold values AetherGuide doesn't expect (a setting that became text, a
-- step number that isn't a number, a list that isn't a list). Each login,
-- before the tracker starts, AetherGuide checks what it saves and puts back
-- only what is broken:
--   * settings: a value of the wrong kind, or a choice that no longer
--     exists, goes back to its default;
--   * the tracker's place, size and look: broken numbers go back to default;
--   * your progress: a step number that isn't a whole number from 1 up goes
--     back to the start of that guide; broken lists are emptied;
--   * your saved and imported routes: anything that isn't a route is dropped.
-- Anything it repaired is said once in chat. A game that closed without
-- logging out (a crash) is noticed and mentioned. /ag repair checks again
-- and says what it found.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DR = {}
Engine.DataRepair = DR

local function WholeFrom1(v) return type(v) == "number" and v >= 1 and v == math.floor(v) and v < 1e7 end
local function Num(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi end

-- Check the account's saved data. Returns the list of fixes (plain words).
function DR.RepairAccount(db, defs)
    local fixes = {}
    if type(db) ~= "table" then return fixes end
    for _, def in ipairs(defs or {}) do
        local v, d = db[def.key], def.default
        if v ~= nil and d ~= nil then
            local bad = type(v) ~= type(d)
            if not bad and def.choices then
                bad = true
                for _, c in ipairs(def.choices) do if c.value == v then bad = false end end
            end
            if bad then
                db[def.key] = d
                fixes[#fixes + 1] = (L["the \"%s\" setting was put back to its default"]):format(L[def.label])
            end
        end
    end
    local g = db.glass
    if g ~= nil and type(g) ~= "table" then db.glass = nil; fixes[#fixes + 1] = L["the tracker's look was reset"]
    elseif type(g) == "table" then
        local broken = (g.bgAlpha ~= nil and not Num(g.bgAlpha, 0, 1)) or (g.scale ~= nil and not Num(g.scale, 0.3, 3))
        for _, k in ipairs({ "borderColor", "bgColor" }) do
            local c = g[k]
            if c ~= nil then
                if type(c) ~= "table" then broken = true
                else for i = 1, 3 do if not Num(c[i], 0, 1) then broken = true end end end
            end
        end
        if broken then
            g.bgAlpha, g.scale, g.bgColor, g.borderColor, g.themeKey = 0.88, 1.0, { 0.04, 0.035, 0.03 }, { 0.66, 0.52, 0.17, 1.0 }, "goldtrim"
            fixes[#fixes + 1] = L["the tracker's look was reset"]
        end
    end
    local p = db.point
    if p ~= nil and (type(p) ~= "table" or type(p[1]) ~= "string" or type(p[4] or 0) ~= "number" or type(p[5] or 0) ~= "number") then
        db.point = nil
        fixes[#fixes + 1] = L["the tracker's place on screen was reset"]
    end
    local s = db.size
    if s ~= nil and (type(s) ~= "table" or (s.w ~= nil and not Num(s.w, 50, 5000)) or (s.h ~= nil and not Num(s.h, 50, 5000))) then
        db.size = nil
        fixes[#fixes + 1] = L["the tracker's size was reset"]
    end
    for _, k in ipairs({ "importedGuides", "recordedGuides" }) do
        local list = db[k]
        if list ~= nil and type(list) ~= "table" then
            db[k] = {}
            fixes[#fixes + 1] = L["a broken list of saved routes was emptied"]
        elseif type(list) == "table" then
            local dropped = 0
            for id, r in pairs(list) do
                -- Imported routes are saved as the route text the player
                -- pasted (AG1:/AG2:...), recorded ones as tables.
                local ok = type(r) == "table" or (k == "importedGuides" and type(r) == "string" and r:match("^%s*AG%d+:") ~= nil)
                if not ok then list[id] = nil; dropped = dropped + 1 end
            end
            if dropped > 0 then fixes[#fixes + 1] = (L["%d broken saved routes were removed"]):format(dropped) end
        end
    end
    if db.reports ~= nil and type(db.reports) ~= "table" then db.reports = nil; fixes[#fixes + 1] = L["a broken list of step reports was emptied"] end
    return fixes
end

-- Check this character's progress. steps(id) gives a guide's step count
-- when it's loaded. Returns the list of fixes.
function DR.RepairCharacter(cdb, steps)
    local fixes = {}
    if type(cdb) ~= "table" then return fixes end
    if cdb.activeGuideId ~= nil and type(cdb.activeGuideId) ~= "string" then
        cdb.activeGuideId, cdb.stepIndex = nil, 1
        fixes[#fixes + 1] = L["the guide you were on couldn't be read, so none is picked"]
    end
    if not WholeFrom1(cdb.stepIndex) then
        cdb.stepIndex = 1
        fixes[#fixes + 1] = L["your step number was broken, so the guide starts from its first step (done steps are still skipped)"]
    else
        local n = cdb.activeGuideId and steps and steps(cdb.activeGuideId)
        if n and cdb.stepIndex > n + 1 then
            cdb.stepIndex = n + 1
            fixes[#fixes + 1] = L["your step number was past the end of the guide"]
        end
    end
    for _, k in ipairs({ "guideProgress", "skippedSteps", "dismissedZonePrompts" }) do
        if cdb[k] ~= nil and type(cdb[k]) ~= "table" then
            cdb[k] = {}
            fixes[#fixes + 1] = L["a broken list in your progress was emptied"]
        end
    end
    local dropped = 0
    for id, idx in pairs(cdb.guideProgress or {}) do
        if type(id) ~= "string" or not WholeFrom1(idx) then cdb.guideProgress[id] = nil; dropped = dropped + 1 end
    end
    if dropped > 0 then fixes[#fixes + 1] = (L["%d broken guide progress marks were removed"]):format(dropped) end
    return fixes
end

local function StepCount(id)
    local g = Engine.GetGuide and Engine:GetGuide(id)
    return g and type(g.steps) == "table" and #g.steps or nil
end
DR.StepCount = StepCount -- the 11.0 load check (FoundationSaves.lua) repairs with it too

function DR:Run()
    local fixes = DR.RepairAccount(AetherGuideDB, Engine.settingDefs)
    for _, f in ipairs(DR.RepairCharacter(AetherGuideCharDB, StepCount)) do fixes[#fixes + 1] = f end
    return fixes
end

-- Saved data that was repaired is a fix-it message: it shows even with the
-- chat helpers off.
local function Say(text)
    local msg = Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text
    local Q = Engine.QuietChat
    if Q and Q.Say then Q:Say(msg) else AetherGuide.Out(msg) end
end

function DR:Tell(fixes, crashed)
    if #fixes == 0 then return false end
    Say(crashed and L["the game didn't close normally last time. Some saved data was broken and has been repaired:"]
        or L["some saved data was broken and has been repaired:"])
    for _, f in ipairs(fixes) do AetherGuide.Out("  " .. f) end
    return true
end

Engine:RegisterSlash("repair", function(rest)
    if Engine.Compatibility then return Engine.Compatibility.Repair(rest) end
    local Q = Engine.Quarantine
    if Q and Q:Slash(rest) then return end -- /ag repair restore
    local fixes = DR:Run()
    if not DR:Tell(fixes, false) and not (Q and #Q:List() > 0) then Say(L["saved data checked: nothing broken."]) end
end, L["check AetherGuide's saved data and repair what's broken"])

-- At load (before the tracker reads anything) and at logout.
local events = AetherGuide:EventFrame("DataRepair")
AetherGuide.SafeRegister(events, "ADDON_LOADED")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
events:SetScript("OnEvent", Engine:Guard("data repair", function(_, event, name)
    if event == "PLAYER_LOGOUT" then
        if AetherGuideDB then AetherGuideDB.sessionOpen = nil end
        return
    end
    if name ~= ADDON_NAME or DR.checked then return end
    DR.checked = true
    DR.crashed = type(AetherGuideDB) == "table" and AetherGuideDB.sessionOpen == true
    local Q = Engine.Quarantine -- set wrong entries aside first, so nothing below deletes them
    if Q and not Q.checked then Q.checked = true; Q.found = Q:Run() end
    -- 11.0: the load check (FoundationSaves.lua) already repaired the saved
    -- data before it opened; what it put right is said here too.
    local fixes = DR.staged or {}
    DR.staged = nil
    for _, f in ipairs(DR:Run()) do fixes[#fixes + 1] = f end
    DR.found = fixes
    if AetherGuideDB then AetherGuideDB.sessionOpen = true end
end))
Engine:RegisterCallback("ENGINE_READY", function()
    if DR.found then DR:Tell(DR.found, DR.crashed); DR.found = nil end
end)
