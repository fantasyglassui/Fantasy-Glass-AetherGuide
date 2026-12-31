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

function Gate:Stage(account, character, calibration)
    local converting = type(character)=="table" and character.remasterSchema==nil
    local issue = self:Inspect(account,character,calibration,converting)
    if issue then return nil, issue end
    local a, c = account or {}, character or {}
    local oldAccount, oldCharacter = a.remasterSchema ~= self.version, c.remasterSchema ~= self.version
    if not oldAccount and not oldCharacter and c.developmentSaveSchema == E.SAVE_SCHEMA_VERSION then
        return {account=a, character=c, calibration=calibration, changed=false}
    end
    local function copy(store)
        return copyStore(store,{seen={},stack={},left=250000},1)
    end
    local candidate = {account=copy(a), character=copy(c), calibration=calibration, changed=true}
    a, c = candidate.account, candidate.character
    -- Old migrations round bad positions to plausible steps. Preserve those
    -- records before migration, on the detached candidate only.
    if converting and c.guideProgress and E.Quarantine then
        for id,v in pairs(c.guideProgress) do
            local n=tonumber(v)
            if type(id)=="string" and n and n>=1 and n%1==0 then c.guideProgress[id]=n end
        end
        local progress = {account={},character={guideProgress=E.Quarantine.SCHEMA.character.guideProgress}}
        local found, problem = E.Quarantine.Check(a,c,E.CharacterKey and E:CharacterKey(),
            time and time() or 0,progress)
        if problem then return nil, problem end
        candidate.setAside=found
    end
    if oldAccount then prepareRewards(a) end
    if oldCharacter and c.ownSettings then
        local inherited = c.ownSettings.autoPickReward==nil and a.rewardReviewPending==true
        prepareRewards(c.ownSettings)
        if inherited then c.ownSettings.rewardReviewPending=true end
    end
    -- Run the upgrade list on the candidate only. No writes to calibration.
    if E.Resilience then
        for _, upgrade in ipairs(E.Resilience.UPGRADES) do
            if account or upgrade.id ~= "look" then upgrade.run(a,c) end
        end
    else
        E:MigrateDevelopmentState(c)
    end
    if not account then
        a.firstRun, a.seenNews, a.lookVersion = true, "3.6", 2
        a.glass = {bgColor={0.04,0.035,0.03},themeKey="goldtrim"}
    end
    if c.developmentSaveSchema ~= E.SAVE_SCHEMA_VERSION then return nil,"incomplete conversion" end
    issue = self:Inspect(a,c,calibration)
    if issue then return nil,issue end
    a.remasterSchema, c.remasterSchema = self.version, self.version
    return candidate
end

function Gate:Open()
    local ok, nextState, reason = pcall(self.Stage,self,AetherGuideDB,AetherGuideCharDB,AetherGuideCalibrationDB)
    local Q=E.Quarantine
    if ok and nextState and Q and Q.Check then
        local ran,found,problem=pcall(Q.Check,nextState.account,nextState.character,
            E.CharacterKey and E:CharacterKey(),time and time() or 0)
        if not ran or problem then
            nextState,reason=nil,ran and problem or "quarantine check"
        else
            for _,record in ipairs(nextState.setAside or {}) do found[#found+1]=record end
            Q.checked,Q.found=true,found
        end
    end
    if not ok or not nextState then
        E.saveBlocked = ok and reason or "conversion failed"
        if print then print(L["AetherGuide paused (%s). Keep your backup and check the matching version."]:format(E.saveBlocked)) end
        return false
    end
    AetherGuideDB, AetherGuideCharDB = nextState.account, nextState.character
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
