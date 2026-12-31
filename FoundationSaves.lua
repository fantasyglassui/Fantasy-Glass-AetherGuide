-- Remastered foundation: preflight the linked stores before the event hub
-- dispatches ADDON_LOADED to defaults, quarantine or individual subscribers.
local addon = ...
local E = AetherGuide
local L = E.L or setmetatable({}, {__index=function(_,key) return key end})
local Gate = { version = 1 }
E.FoundationSaves = Gate

local function compatible(value, max)
    if value == nil then return true end
    local n = tonumber(value)
    return n and n >= 0 and n <= max and n == math.floor(n)
end

local function denseList(list)
    if type(list)~="table" then return false end
    local count=0
    for key in pairs(list) do
        if type(key)~="number" or key%1~=0 or key<1 or key>#list then return false end
        count=count+1
    end
    return count==#list
end

function Gate:Inspect(account, character, calibration, converting)
    if account ~= nil and type(account) ~= "table" then return "account format" end
    if character ~= nil and type(character) ~= "table" then return "character format" end
    if calibration ~= nil and type(calibration) ~= "table" then return "calibration format" end
    for name, store in pairs({account=account, character=character, calibration=calibration}) do
        if not compatible(store.developmentSaveSchema, E.SAVE_SCHEMA_VERSION)
            or not compatible(store.remasterSchema, self.version)
            or not compatible(store.schema, name == "calibration" and 1 or E.SAVE_SCHEMA_VERSION) then
            return name .. " version"
        end
    end
    if calibration and calibration.sessions ~= nil and type(calibration.sessions) ~= "table" then
        return "calibration sessions"
    end
    if character then
        local book=character.craftOrders
        if book~=nil then
            if type(book)~="table" or (book.list~=nil and not denseList(book.list)) then return "workshop orders" end
            for _,o in ipairs(book.list or {}) do
                if type(o)~="table" or type(o.who)~="string" or type(o.id)~="number" or o.id%1~=0 or o.id<1
                    or type(o.count)~="number" or o.count%1~=0 or o.count<1
                    or (o.added~=nil and type(o.added)~="number") then return "workshop order" end
            end
        end
        if E.LevelingProfiles and not E.LevelingProfiles:Valid(character.levelingPlan) then return "leveling profile" end
        local r=type(character.adaptive)=="table" and character.adaptive.returnTo
        if type(r)=="table" and r.classTrip~=nil then
            local function positive(n) return type(n)=="number" and n>0 and n%1==0 end
            if r.classTrip~=true or type(r.id)~="string" or type(r.destination)~="string"
                or not r.destination:match("^pack_dc_class_") or type(r.identity)~="string"
                or type(r.profile)~="string" or type(r.branch)~="string" or not positive(r.quest)
                or not positive(r.index) or (r.anchor~=nil and not positive(r.anchor)) then return "class trip" end
        end
        local review=character.campaignZoneScope
        if review~=nil then
            local function count(v) return type(v)=="number" and v>=0 and v%1==0 end
            if type(review)~="table" or type(review.key)~="string" or type(review.stamp)~="string"
                or not count(review.done) or not count(review.eligible) or review.done>review.eligible then return "zone review" end
        end
        local repair=character.campaignRepair
        if repair~=nil then
            local function pos(v) return type(v)=="number" and v>0 and v%1==0 end
            local function coord(v) return type(v)=="number" and v>=0 and v<=1 end
            if type(repair)~="table" or type(repair.guide)~="string" or type(repair.branch)~="string"
                or not pos(repair.step) or not pos(repair.anchor) or not pos(repair.quest)
                or type(repair.identity)~="string" or type(repair.profile)~="string" or type(repair.text)~="string"
                or (repair.action~="ACCEPT" and repair.action~="COMPLETE" and repair.action~="TURNIN")
                or (repair.map~=nil and not (pos(repair.map) and coord(repair.x) and coord(repair.y)))
                or (repair.warning~=nil and type(repair.warning)~="string")
                or (repair.index~=nil and (not pos(repair.index) or type(repair.targetIdentity)~="string"))
                or (repair.index==nil and (not pos(repair.npc) or repair.action~="ACCEPT" or not repair.map))
                or (repair.watch~=nil and (repair.watch~=true or not repair.chainRoot
                    or repair.map~=nil or repair.zoneMap~=nil or repair.x~=nil or repair.y~=nil))
                or (repair.chainRoot~=nil and (not pos(repair.chainRoot)
                    or repair.map~=repair.zoneMap or type(repair.zoneGuide)~="string"
                    or (not repair.zoneGuide:match("^complete_") and repair.zoneGuide~="campaign_source_"..repair.quest)))
                or (repair.zoneGuide~=nil and (type(repair.zoneGuide)~="string" or repair.zoneGuide==""
                    or not pos(repair.index) or (not repair.watch and (not pos(repair.zoneMap) or not pos(repair.map)))))
                or (type(r)=="table" and r.classTrip) then return "quest recovery" end
        end
        if character.journeyStopped~=nil and type(character.journeyStopped)~="boolean" then return "stop marker" end
        if character.checkpoints~=nil and not denseList(character.checkpoints) then return "checkpoint list" end
        for _,checkpoint in ipairs(character.checkpoints or {}) do
            if type(checkpoint)~="table" or (not checkpoint.cleared and
                (type(checkpoint.guide)~="string" or type(checkpoint.index)~="number" or
                 checkpoint.index<1 or checkpoint.index%1~=0)) then return "checkpoint record" end
        end
        local cp=character.journeyCheckpoint
        if cp~=nil and (type(cp)~="table" or type(cp.guide)~="string" or
            type(cp.index)~="number" or cp.index<1 or cp.index%1~=0 or
            (cp.branch~=nil and type(cp.branch)~="string") or
            (cp.stepId~=nil and type(cp.stepId)~="string")) then return "saved objective" end
        if character.journeyReceipts ~= nil then
            local r = character.journeyReceipts
            if not denseList(r) or #r > 32 then return "quest receipts" end
            for i,id in pairs(r) do
                if type(i)~="number" or i%1~=0 or i<1 or i>#r or type(id)~="number"
                    or id%1~=0 or id<1 or id>=2147483648 then return "quest receipt" end
            end
        end
        if character.ownSettings ~= nil and type(character.ownSettings) ~= "table" then return "private settings" end
        if character.activeGuideId ~= nil and type(character.activeGuideId) ~= "string" then return "guide identity" end
        if character.owner and E.CharacterKey then
            local me = E:CharacterKey()
            if me and me ~= character.owner then return "character owner" end
        end
        for _, field in ipairs({"guideProgress","routeChoices","skippedSteps","pathProgress","checkpoints","routeLayouts"}) do
            if character[field] ~= nil and type(character[field]) ~= "table" then return field end
        end
        local position = character.stepIndex
        if position ~= nil and (not tonumber(position) or tonumber(position)<1
            or tonumber(position)%1 ~= 0) then return "step position" end
        for id, v in pairs(character.guideProgress or {}) do
            if type(id) ~= "string" or not tonumber(v) or tonumber(v)<1 or tonumber(v)%1 ~= 0 then
                if not converting or id==character.activeGuideId or not E.Quarantine then
                    return "saved guide position"
                end
            end
        end
    end
end

-- Only the first conversion needs a copy. Keep opaque keys intact. Reject
-- cycles, excessive depth or oversized candidates instead of dropping data.
local function copyStore(t, state, depth)
    if type(t) ~= "table" then return t end
    if depth > 48 or state.stack[t] then error("unsupported save nesting") end
    if state.seen[t] then return state.seen[t] end
    local out = {}
    state.seen[t], state.stack[t] = out, true
    for k, v in pairs(t) do
        state.left = state.left - 1
        if state.left < 0 then error("save too large to convert") end
        out[k] = copyStore(v, state, depth+1)
    end
    state.stack[t] = nil
    return out
end

local function prepareRewards(store)
    if not store then return end
    -- Neither a v10 default nor an imported setting proves local consent.
    store.rewardReviewPending = store.autoPickReward == true
    store.autoPickReward, store.rewardConsent = false, false
end

-- 11.0: only a schema number above what this version reads is a save from a
-- newer AetherGuide. Anything else that isn't a version this version knows
-- ("NaN", a list, -1, 2.5, 99.5) is damage: it is set aside and the save upgraded.
local function newer(value, max)
    local n = type(value)=="number" and value or (type(value)=="string" and tonumber(value)) or nil
    return n ~= nil and n == n and n ~= math.huge and n % 1 == 0 and n > max
end
local function markers(name)
    return {
        {"developmentSaveSchema", E.SAVE_SCHEMA_VERSION},
        {"remasterSchema", Gate.version},
        {"schema", name == "calibration" and 1 or E.SAVE_SCHEMA_VERSION},
    }
end

-- The store that holds a save from a newer AetherGuide, or nil.
function Gate:Newer(account, character, calibration)
    for _, name in ipairs({"account","character","calibration"}) do
        local store = ({account=account, character=character, calibration=calibration})[name]
        if type(store) == "table" then
            for _, m in ipairs(markers(name)) do
                if newer(store[m[1]], m[2]) then return name .. " version" end
            end
        end
    end
end

-- Where each value Inspect refuses lives on the character, so the repair
-- can set it aside (Quarantine.lua): a field name, or { record, field }.
local REJECTED = {
    ["workshop orders"]="craftOrders", ["workshop order"]="craftOrders",
    ["leveling profile"]="levelingPlan", ["class trip"]={"adaptive","returnTo"},
    ["zone review"]="campaignZoneScope", ["quest recovery"]="campaignRepair",
    ["stop marker"]="journeyStopped", ["checkpoint list"]="checkpoints",
    ["checkpoint record"]="checkpoints", ["saved objective"]="journeyCheckpoint",
    ["quest receipts"]="journeyReceipts", ["quest receipt"]="journeyReceipts",
    ["private settings"]="ownSettings", ["guide identity"]="activeGuideId",
    ["step position"]="stepIndex",
    guideProgress="guideProgress", routeChoices="routeChoices", skippedSteps="skippedSteps",
    pathProgress="pathProgress", checkpoints="checkpoints", routeLayouts="routeLayouts",
}
Gate.REJECTED = REJECTED

-- Repairs on the detached candidate, before the upgrade list reads it:
-- what can't be read is set aside (account.quarantine, said in chat and
-- listed by /ag repair), then 10.1.3's checks (Quarantine.lua, then
-- DataRepair.lua) run. Returns the records set aside, the repairs made
-- (plain words) and, for something no repair can make readable, the issue.
local function record(found, now, where, who, sub, key, value)
    found[#found+1] = {at=now, where=where, who=who, sub=sub, key=key, whole=key==nil or nil, value=value}
end

-- A one-level copy. The gate edits a record only through one of these, so a
-- record it shares with the saved tables (a save too large to copy whole,
-- see Stage) is never changed in place.
local function shallow(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

function Gate:SetAsideRejected(a, c, calibration, converting, who, now, found)
    for _ = 1, 64 do
        local issue = self:Inspect(a, c, calibration, converting)
        if not issue then return end
        local spot = REJECTED[issue]
        if issue == "character owner" and type(c.owner) ~= "string" then spot = "owner" end
        if issue == "saved guide position" then
            -- Only a position that isn't a step number (Inspect's own test).
            local progress = shallow(c.guideProgress)
            for id, v in pairs(c.guideProgress) do
                local n = tonumber(v)
                if type(id) ~= "string" or not n or n < 1 or n % 1 ~= 0 then
                    record(found, now, "character", who, "guideProgress", id, v)
                    progress[id] = nil
                end
            end
            c.guideProgress = progress
        elseif type(spot) == "table" then
            local holder = shallow(c[spot[1]])
            record(found, now, "character", who, spot[1], spot[2], holder[spot[2]])
            holder[spot[2]] = nil
            c[spot[1]] = holder
        elseif spot and c[spot] ~= nil then
            record(found, now, "character", who, spot, nil, c[spot])
            c[spot] = nil
        else
            return issue
        end
    end
    return "saved data repair"
end

-- The gate's own records go into the candidate's set-aside list.
local function keep(a, records)
    if #records == 0 then return end
    local q = type(a.quarantine) == "table" and shallow(a.quarantine) or {}
    for _, r in ipairs(records) do q[#q+1] = r end
    if E.Quarantine and E.Quarantine.Trim then E.Quarantine.Trim(q) end
    a.quarantine = q
end

-- partial: the candidate is a copy of the top level only (Stage, a save too
-- large to copy whole). Then only what Inspect refuses is set aside here, on
-- that top level; 10.1.3's checks still run once AetherGuide opens (Open's
-- Quarantine check, DataRepair at ADDON_LOADED), on the saved data as 10.1.3
-- did, and only on what is broken.
function Gate:Repair(candidate, account, character, converting, partial)
    local a, c = candidate.account, candidate.character
    local who, now = E.CharacterKey and E:CharacterKey(), time and time() or 0
    local found, fixes = {}, {} -- found: what the gate itself sets aside
    -- Saved variables that aren't tables (a cut-off file) start afresh; what
    -- was there is kept in the set-aside list.
    if account ~= nil and type(account) ~= "table" then record(found, now, "file", who, "AetherGuideDB", nil, account) end
    if character ~= nil and type(character) ~= "table" then record(found, now, "file", who, "AetherGuideCharDB", nil, character) end
    -- A broken set-aside list is rebuilt from the records in it; anything
    -- else in it is kept as a record of its own.
    local q = a.quarantine
    if q ~= nil then
        local kept, keys, ok = {}, {}, type(q) == "table"
        if ok then
            for k, v in pairs(q) do
                if type(k) == "number" and k % 1 == 0 and k >= 1 and type(v) == "table" then keys[#keys+1] = k
                else ok = false; record(found, now, "file", who, "quarantine", k, v) end
            end
            table.sort(keys)
            for i, k in ipairs(keys) do kept[i] = q[k] end
            if #kept ~= #keys or #keys ~= #q then ok = false end
        else
            record(found, now, "file", who, "quarantine", nil, q)
        end
        if not ok then a.quarantine = kept end
    end
    -- Schema markers that aren't a version this version knows.
    for name, store in pairs({account=a, character=c}) do
        for _, m in ipairs(markers(name)) do
            if not compatible(store[m[1]], m[2]) then
                record(found, now, name, who, m[1], nil, store[m[1]])
                store[m[1]] = nil
            end
        end
    end
    -- Calibration is development telemetry: a broken file starts afresh.
    local cal = candidate.calibration
    if cal ~= nil and type(cal) ~= "table" then
        record(found, now, "file", who, "AetherGuideCalibrationDB", nil, cal)
        candidate.calibration, candidate.calibrationChanged = nil, true
    elseif cal ~= nil then
        -- Each of the three markers Inspect reads, and the sessions list. (A
        -- whole number above this version never gets here: Stage pauses first.)
        local bad = {}
        for _, m in ipairs(markers("calibration")) do
            if not compatible(cal[m[1]], m[2]) then bad[#bad+1] = m[1] end
        end
        if cal.sessions ~= nil and type(cal.sessions) ~= "table" then bad[#bad+1] = "sessions" end
        if #bad > 0 then
            local copy = {}
            for k, v in pairs(cal) do copy[k] = v end
            for _, key in ipairs(bad) do
                record(found, now, "file", who, "AetherGuideCalibrationDB", key, copy[key])
                copy[key] = nil
            end
            candidate.calibration, candidate.calibrationChanged = copy, true
        end
    end
    -- Positions saved as text ("5") are positions; keep them as numbers.
    if not partial and type(c.guideProgress) == "table" then
        for id, v in pairs(c.guideProgress) do
            local n = tonumber(v)
            if type(v) == "string" and type(id) == "string" and n and n >= 1 and n % 1 == 0 then c.guideProgress[id] = n end
        end
    end
    -- 10.1.3's repairs: wrong entries set aside first, then put right.
    local Q, more = E.Quarantine, {}
    if not partial and Q and Q.Check then
        -- (Quarantine lists its records in the candidate itself.)
        local problem
        more, problem = Q.Check(a, c, who, now, nil, nil, true)
        if problem then
            more = {}
            if E.Print then E:Print("AetherGuide / " .. problem .. ". Keep your backup.") end
        end
    end
    local DR = E.DataRepair
    if not partial and DR and DR.RepairAccount then
        -- No step saved yet is step 1 (Core.lua's defaults), not damage.
        if c.stepIndex == nil then c.stepIndex = 1 end
        for _, f in ipairs(DR.RepairAccount(a, E.settingDefs)) do fixes[#fixes+1] = f end
        for _, f in ipairs(DR.RepairCharacter(c, DR.StepCount)) do fixes[#fixes+1] = f end
    end
    -- Whatever Inspect would still refuse is set aside too.
    local issue = self:SetAsideRejected(a, c, candidate.calibration, converting, who, now, found)
    if issue then return nil, issue end
    keep(a, found)
    for _, r in ipairs(more) do found[#found+1] = r end
    return found, fixes
end

function Gate:Stage(account, character, calibration)
    local issue = self:Newer(account, character, calibration)
    if issue then return nil, issue end
    local tables = (account == nil or type(account) == "table") and (character == nil or type(character) == "table")
    local converting = type(character)=="table" and character.remasterSchema==nil
    local damaged = not tables or self:Inspect(account,character,calibration,converting) ~= nil
    if not damaged and type(account) == "table" and account.quarantine ~= nil then
        local q = account.quarantine
        damaged = not denseList(q)
        for _, r in ipairs(type(q) == "table" and q or {}) do if type(r) ~= "table" then damaged = true end end
    end
    local a = type(account) == "table" and account or {}
    local c = type(character) == "table" and character or {}
    local oldAccount, oldCharacter = a.remasterSchema ~= self.version, c.remasterSchema ~= self.version
    if not damaged and not oldAccount and not oldCharacter and c.developmentSaveSchema == E.SAVE_SCHEMA_VERSION then
        return {account=a, character=c, calibration=calibration, changed=false}
    end
    local function copy(store)
        return copyStore(store,{seen={},stack={},left=250000},1)
    end
    local copied, account2 = pcall(copy, a)
    local character2
    if copied then copied, character2 = pcall(copy, c) end
    local candidate, tooBig
    if not copied then tooBig = character2 or account2 end
    if copied then
        candidate = {account=account2, character=character2, calibration=calibration, changed=true}
    else
        -- Too large or too deep to copy whole (copyStore's limits). An 11.0
        -- save with damage is repaired on a copy of its top level: what the
        -- gate sets aside is taken off that copy (a record it edits is copied
        -- first), and every other value stays the very same one, unchanged.
        -- A save that still needs converting can't be: the upgrades change
        -- records deep inside, so it pauses as before, untouched.
        if oldAccount or oldCharacter then error(tooBig, 0) end
        candidate = {account=shallow(a), character=shallow(c), calibration=calibration, changed=true}
    end
    a, c = candidate.account, candidate.character
    -- Repair first, on the detached candidate only: old migrations round bad
    -- positions to plausible steps and can't read damaged values.
    local found, fixes = self:Repair(candidate, account, character, converting, tooBig ~= nil)
    if not found then return nil, fixes end
    candidate.setAside, candidate.repaired = found, fixes
    oldAccount, oldCharacter = a.remasterSchema ~= self.version, c.remasterSchema ~= self.version
    -- A version marker set aside above leaves a save that needs converting.
    if tooBig and (oldAccount or oldCharacter or c.developmentSaveSchema ~= E.SAVE_SCHEMA_VERSION) then error(tooBig, 0) end
    if oldAccount then prepareRewards(a) end
    if oldCharacter and c.ownSettings then
        local inherited = c.ownSettings.autoPickReward==nil and a.rewardReviewPending==true
        prepareRewards(c.ownSettings)
        if inherited then c.ownSettings.rewardReviewPending=true end
    end
    -- Run the upgrade list on the candidate only. No writes to calibration.
    if E.Resilience then
        for _, upgrade in ipairs(E.Resilience.UPGRADES) do
            if type(account) == "table" or upgrade.id ~= "look" then upgrade.run(a,c) end
        end
    else
        E:MigrateDevelopmentState(c)
    end
    if type(account) ~= "table" then
        a.firstRun, a.seenNews, a.lookVersion = true, "3.6", 2
        a.glass = {bgColor={0.04,0.035,0.03},themeKey="goldtrim"}
    end
    if c.developmentSaveSchema ~= E.SAVE_SCHEMA_VERSION then return nil,"incomplete conversion" end
    -- Anything the upgrades left that can't be used is set aside as well.
    local late = {}
    issue = self:SetAsideRejected(a, c, candidate.calibration, false,
        E.CharacterKey and E:CharacterKey(), time and time() or 0, late)
    if issue then return nil,issue end
    keep(a, late)
    for _, r in ipairs(late) do found[#found+1] = r end
    a.remasterSchema, c.remasterSchema = self.version, self.version
    return candidate
end

-- What /ag repair does while AetherGuide is paused: the same repair, on a
-- copy. Only a save it can make readable is written back, and AetherGuide
-- stays paused until the next /reload.
function Gate:RepairPaused()
    local ok, nextState, reason = pcall(self.Stage,self,AetherGuideDB,AetherGuideCharDB,AetherGuideCalibrationDB)
    if not ok or not nextState then
        local why = ok and reason or "conversion failed"
        if print then print(L["AetherGuide paused (%s). Keep your backup and check the matching version."]:format(why)) end
        return false
    end
    AetherGuideDB, AetherGuideCharDB = nextState.account, nextState.character
    if nextState.calibrationChanged then AetherGuideCalibrationDB = nextState.calibration end
    local DR, Q = E.DataRepair, E.Quarantine
    if DR and DR.Tell then DR:Tell(nextState.repaired or {}, false) end
    local line = Q and Q.Summary and Q.Summary(nextState.setAside)
    if line and E.Print then E:Print(line) end
    if E.Print then E:Print(L["Saved data repaired. Type /reload to start AetherGuide."]) end
    return true
end

function Gate:Open()
    local ok, nextState, reason = pcall(self.Stage,self,AetherGuideDB,AetherGuideCharDB,AetherGuideCalibrationDB)
    local Q=E.Quarantine
    if ok and nextState and Q and Q.Check then
        local ran,found,problem=pcall(Q.Check,nextState.account,nextState.character,
            E.CharacterKey and E:CharacterKey(),time and time() or 0)
        -- The data passed the check above; a full set-aside list only means
        -- nothing more is set aside (as 10.1.3 did), not a pause.
        if not ran then
            if E.ReportError then pcall(E.ReportError,E,"checking saved data",found) end
            found={}
        elseif problem then
            if E.Print then E:Print("AetherGuide / "..problem..". Keep your backup.") end
            found={}
        end
        for _,record in ipairs(nextState.setAside or {}) do found[#found+1]=record end
        Q.checked,Q.found=true,found
    end
    if not ok or not nextState then
        E.saveBlocked = ok and reason or "conversion failed"
        if print then print(L["AetherGuide paused (%s). Keep your backup and check the matching version."]:format(E.saveBlocked)) end
        return false
    end
    AetherGuideDB, AetherGuideCharDB = nextState.account, nextState.character
    if nextState.calibrationChanged then AetherGuideCalibrationDB = nextState.calibration end
    if E.DataRepair and nextState.repaired and #nextState.repaired > 0 then E.DataRepair.staged = nextState.repaired end
    self.open, self.converted = true, nextState.changed
    return true
end

function Gate:Allow(event, name)
    if E.saveBlocked or (E.FoundationRecovery and E.FoundationRecovery.closed) then return false end
    if event == "ADDON_LOADED" and name == addon and not self.open then return self:Open() end
    return self.open == true
end

function E:SetRewardConsent(on)
    if self.saveBlocked or not AetherGuideDB then return false end
    AetherGuideDB.rewardConsent = on == true
    AetherGuideDB.autoPickReward = on == true
    AetherGuideDB.rewardReviewPending = false
    return true
end
