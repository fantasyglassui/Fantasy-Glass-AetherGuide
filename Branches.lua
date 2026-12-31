-- AetherGuide/Branches.lua
-- Routes that branch (roadmap #82) and choose your path (#44), engine side.
-- Step fields (see docs/2.0-CONTRIBUTING.md):
--   profession = "Mining" (or a list), minSkill = 75   only for characters with it
--   choice = "darkshore"                              only when that option is picked
--   rep = { factionId = 1234, standing = 5 }          only with that reputation or better
-- A guide that has choices lists them in guide.choices:
--   { { group = "20-25", text = "Where to go at 20",
--       options = { { id = "darkshore", text = "Darkshore" }, { id = "westfall", text = "Westfall" } } } }
-- The first option of a group is the default. Picks are saved per character
-- (AetherGuideCharDB.routeChoices[guideId][group] = optionId), and so is your
-- place on each path (AetherGuideCharDB.pathProgress, see SetChoice).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Branches = {}
Engine.Branches = Branches

---------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------
-- English names by skill line, so routes can say "Mining" on any client language.
local SKILL_LINES = {
    [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
    [182] = "Herbalism", [186] = "Mining", [393] = "Skinning", [165] = "Leatherworking",
    [197] = "Tailoring", [356] = "Fishing", [185] = "Cooking", [129] = "First Aid",
    [755] = "Jewelcrafting", [773] = "Inscription", [794] = "Archaeology", [633] = "Lockpicking",
}
local capCache = {}
local profCache

local function addRank(list, name, rank, cap)
    if type(name) ~= "string" or name == "" then return end
    local key = name:lower()
    list[key] = math.max(list[key] or 0, tonumber(rank) or 0)
    if tonumber(cap) then capCache[key] = math.max(capCache[key] or 0, tonumber(cap)) end
end

function Branches:ReadProfessions()
    local list, aliases = {}, {}
    capCache = {}
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e, f = pcall(GetProfessions)
        if ok then
            for _, index in pairs({a,b,c,d,e,f}) do
                local valid, name, _, rank, cap, _, _, id = pcall(GetProfessionInfo,index)
                if valid and type(name) == "string" then
                    local english = SKILL_LINES[tonumber(id)]
                    addRank(list, name, rank, cap)
                    addRank(list, english, rank, cap)
                    aliases[name:lower()] = english
                end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        for id, english in pairs(SKILL_LINES) do
            aliases[english:lower()] = english
            local shown = L[english]
            if type(shown) == "string" then aliases[shown:lower()] = english end
            if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
                local ok, localized = pcall(C_TradeSkillUI.GetTradeSkillDisplayName,id)
                if ok and type(localized) == "string" then aliases[localized:lower()] = english end
            end
        end
        local ok, count = pcall(GetNumSkillLines)
        for i = 1, (ok and tonumber(count) or 0) do
            local valid, name, header, _, rank, _, _, cap = pcall(GetSkillLineInfo,i)
            local english = valid and type(name) == "string" and aliases[name:lower()]
            if english and not header then
                addRank(list, english, rank, cap)
                addRank(list, name, rank, cap)
            end
        end
    end
    profCache = list
    return list
end

function Branches:GetProfessionSkill(name)
    if type(name) ~= "string" then return nil end
    local list = profCache or self:ReadProfessions()
    return list[name:lower()]
end

function Branches:GetProfessionCap(name)
    if type(name)~="string" then return nil end
    if not profCache then self:ReadProfessions() end
    return capCache[name:lower()]
end
function Branches:HasProfession(value, minSkill)
    local names = type(value) == "table" and value or { value }
    for _, name in ipairs(names) do
        local rank = self:GetProfessionSkill(name)
        if rank and rank >= (tonumber(minSkill) or 0) then return true end
    end
    return false
end

-- A step for a profession is hidden only from characters who don't have it.
-- With the profession but not yet the skill (minSkill), the step waits
-- instead, like a pickup you're too low for: it's shown with a note and the
-- route holds there until the skill is reached. The one exception is a
-- TRAVEL stop (a gathering loop's "mine here" stop): there's nothing to wait
-- for there, so it's left out until your skill reaches it, then comes back.
Engine:RegisterStepCondition("profession", function(value, step)
    if not Branches:HasProfession(value) then return false end
    if step and step.action == "TRAVEL" and Branches:SkillShortfall(step) then return false end
    return true
end)

-- The best skill this character has in one of the step's professions, and
-- the skill the step asks for; nil when the step doesn't ask for one.
function Branches:SkillShortfall(step)
    local need = type(step) == "table" and step.profession and tonumber(step.minSkill)
    if not need then return nil end
    local names = type(step.profession) == "table" and step.profession or { step.profession }
    local best, bestName = nil, nil
    for _, name in ipairs(names) do
        local rank = self:GetProfessionSkill(name)
        if rank and (not best or rank > best) then best, bestName = rank, name end
    end
    if best and best < need then return bestName, best, need end
    return nil
end

-- Core queries the profession service directly when deciding availability.

-- Is this step waiting for profession skill? (Any step type: a trainer or
-- gathering step can ask for a skill too.)
function Engine:IsWaitingForSkill(step)
    return Branches:SkillShortfall(step) ~= nil
end

Engine:RegisterNoteLine("skill", function(step)
    local name, have, need = Branches:SkillShortfall(step)
    if not name then return nil end
    return (AetherGuide:ThemeText(L["|cffffb366Needs %s %d:|r you have %d. Raise your skill, then carry on."]))
        :format(L[name], need, have)
end, 12)

---------------------------------------------------------------------------
-- Reputation
---------------------------------------------------------------------------
-- Standing 1-8 (1 Hated ... 4 Neutral, 5 Friendly ... 8 Exalted), or nil if unknown.
function Branches:GetStanding(factionId)
    factionId = tonumber(factionId)
    if not factionId then return nil end
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, data = pcall(C_Reputation.GetFactionDataByID, factionId)
        if ok and type(data) == "table" and data.reaction then return tonumber(data.reaction) end
    end
    if GetFactionInfoByID then
        local ok, name, _, standing = pcall(GetFactionInfoByID, factionId)
        if ok and name and standing then return tonumber(standing) end
    end
    return nil
end

Engine:RegisterStepCondition("rep", function(value)
    if type(value) ~= "table" then return true end
    local need = tonumber(value.standing) or 4
    local have = Branches:GetStanding(value.factionId or value[1])
    return have ~= nil and have >= need
end)

---------------------------------------------------------------------------
-- Choices
---------------------------------------------------------------------------
-- Which guide a step belongs to, so the choice condition (which only gets the
-- step) can read that guide's picks. Built as guides register.
local stepGuide = setmetatable({}, { __mode = "k" })
local function IndexGuide(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return end
    for _, s in ipairs(guide.steps) do
        if type(s) == "table" then stepGuide[s] = guide end
    end
end
for _, g in pairs(Engine:GetAllGuides()) do IndexGuide(g) end
Engine:RegisterCallback("GUIDE_REGISTERED", IndexGuide)

function Branches:GuideHasChoices(guide)
    return type(guide) == "table" and type(guide.choices) == "table" and #guide.choices > 0
end

local function SavedChoices(guideId, create)
    local cdb = AetherGuideCharDB
    if not cdb then return nil end
    if create then
        cdb.routeChoices = cdb.routeChoices or {}
        cdb.routeChoices[guideId] = cdb.routeChoices[guideId] or {}
    end
    return cdb.routeChoices and cdb.routeChoices[guideId]
end

local function FindGroup(guide, groupKey)
    for i, g in ipairs(guide.choices or {}) do
        if g.group == groupKey or i == tonumber(groupKey) then return g, i end
    end
    return nil
end

-- The option picked in a group (its id): the saved pick if it's still an
-- option, otherwise the first option.
function Branches:GetChoice(guide, groupKey)
    local group = type(groupKey) == "table" and groupKey or FindGroup(guide, groupKey)
    if not group or type(group.options) ~= "table" or not group.options[1] then return nil end
    local saved = SavedChoices(guide.id)
    local pick = saved and saved[group.group]
    if pick then
        for _, o in ipairs(group.options) do
            if o.id == pick then return pick end
        end
    end
    return group.options[1].id
end

---------------------------------------------------------------------------
-- Each path keeps its own place
---------------------------------------------------------------------------
-- AetherGuideCharDB.pathProgress[guideId][pathKey] = { step = n }: where this
-- character was on that path (its guideProgress) when it switched away. The
-- path key names every group's pick, so a guide with two choices keeps a
-- place for each combination. Saves from before this have no pathProgress;
-- their place (guideProgress) is the place on the path they're on, so
-- nothing needs converting. Anything that isn't a table is started over.
function Branches:PathKey(guide, proposed)
    local parts = {}
    for i, group in ipairs(guide.choices or {}) do
        parts[#parts + 1] = tostring(group.group or i) .. "=" .. tostring((proposed and proposed[group.group]) or self:GetChoice(guide, group))
    end
    return table.concat(parts, ";")
end

local function PathPlaces(guideId, create)
    local cdb = AetherGuideCharDB
    if not cdb then return nil end
    if type(cdb.pathProgress) ~= "table" then
        if not create then return nil end
        cdb.pathProgress = {}
    end
    if type(cdb.pathProgress[guideId]) ~= "table" then
        if not create then return nil end
        cdb.pathProgress[guideId] = {}
    end
    return cdb.pathProgress[guideId]
end

function Branches:GetPathPlace(guide, key)
    local places = PathPlaces(guide.id)
    local saved = places and places[key or self:PathKey(guide)]
    local n = type(saved) == "table" and tonumber(saved.step)
    if not n then return nil end
    return math.max(1, math.min(math.floor(n), #guide.steps + 1))
end

function Branches:ForgetPathPlaces(guideId)
    local cdb = AetherGuideCharDB
    if cdb and type(cdb.pathProgress) == "table" then cdb.pathProgress[guideId] = nil end
end

-- Is step i done for the place-finding below? Skipped, finished, or a step
-- that can't be done any more. The passed point (the last turn-in you did)
-- isn't used: on the old path it would pass the new path's steps too.
local function DoneForPath(guide, i)
    if Engine:IsStepSkipped(guide.id, i) then return true end
    if not Engine.IsStepDone then return false end
    local passed = Engine.passedPoint and Engine.passedPoint[guide.id]
    if Engine.passedPoint then Engine.passedPoint[guide.id] = 0 end
    local ok, isDone = pcall(Engine.IsStepDone, Engine, guide, i)
    if Engine.passedPoint then Engine.passedPoint[guide.id] = passed end
    return ok and isDone == true
end
Branches.IsStepDoneForPath = function(_, guide, i) return DoneForPath(guide, i) end

-- Where to be on the path just picked. anchor is your place on the old path,
-- oldApplies which steps were on it, saved your place on this path if you've
-- played it. Starts at the saved place, or else at the first step whose
-- "on the route or not" changed. From there, a step only you on the new path
-- need, not done yet and behind your place, is where you go; steps on both
-- paths behind you were passed already, and nothing ahead of you moves you.
function Branches:PlaceOnNewPath(guide, oldApplies, anchor, saved)
    local steps = guide.steps
    local start = saved
    if not start then
        start = #steps + 1
        for i, step in ipairs(steps) do
            if oldApplies[i] ~= Engine:IsStepApplicable(step) then start = i; break end
        end
    end
    if start >= anchor then return saved or anchor end
    for i = start, anchor - 1 do
        if not oldApplies[i] and Engine:IsStepApplicable(steps[i]) and not DoneForPath(guide, i) then
            return i
        end
    end
    return anchor
end

-- Quests a guide turns in on more than one path (a TURNIN for the same quest
-- under different choice values). Cached per guide.
local sharedQuests = setmetatable({}, { __mode = "k" })
local function SharedPathQuests(guide)
    local map = sharedQuests[guide]
    if map then return map end
    local seen = {}
    map = {}
    for _, st in ipairs(guide.steps) do
        if st.action == "TURNIN" and st.questId and st.choice ~= nil then
            local key = type(st.choice) == "table" and table.concat(st.choice, ",") or tostring(st.choice)
            if seen[st.questId] and seen[st.questId] ~= key then map[st.questId] = true end
            seen[st.questId] = seen[st.questId] or key
        end
    end
    sharedQuests[guide] = map
    return map
end

function Branches:IsQuestOnSeveralPaths(guide, questId)
    return SharedPathQuests(guide)[questId] == true
end

-- Does this turn-in count toward the passed point (Core's RefreshPassedPoint,
-- StartAnywhere's DensePassedPoint)? Once you've played more than one path of
-- a guide, a quest that several paths share may have been done on the other
-- one: it still counts as done where it is, but it doesn't mean you passed
-- everything before it on this path.
function Engine:CountsForPassedPoint(guide, step)
    if type(guide) ~= "table" or type(step) ~= "table" or step.choice == nil or not step.questId then return true end
    local places = PathPlaces(guide.id)
    if not (places and next(places)) then return true end
    return not SharedPathQuests(guide)[step.questId]
end

function Branches:SetChoice(guide, groupKey, optionId, review)
    local group = FindGroup(guide, groupKey)
    if not group then return false end
    local found
    for i, o in ipairs(group.options or {}) do
        if o.id == optionId or i == tonumber(optionId) then found = o.id end
    end
    if not found then return false end
    local same = self:GetChoice(guide, group) == found
    -- The path you're already on: nothing else changes (the step you're on stays).
    if same then
        SavedChoices(guide.id, true)[group.group] = found -- kept, so it counts as picked
        return true
    end

    local rr=Engine.CampaignRouteReview
    if rr and rr:Handles(guide) and not review then
        rr:Show(rr:Branch(guide,groupKey,optionId))
        return false,"preview"
    end
    local cdb = AetherGuideCharDB
    local active = Engine:GetActiveGuide()
    local isActive = active and active.id == guide.id
    local anchor = cdb and type(cdb.guideProgress) == "table" and tonumber(cdb.guideProgress[guide.id])
    if not anchor and isActive then anchor = tonumber(cdb.stepIndex) end
    if review then
        if not isActive or review.g~=guide or review.option~=found or review.group~=group.group then return false end
        local saved=SavedChoices(guide.id,true)
        local places=PathPlaces(guide.id,true)
        local oldPick,oldRecord=saved[group.group],places[review.path]
        places[review.path]={step=review.anchor,identity=guide.steps[review.anchor] and
            Engine:StableStepIdentity(guide.steps[review.anchor]) or "end"}
        saved[group.group]=found
        if not Engine:SelectGuide(guide.id,review.target) then
            saved[group.group],places[review.path]=oldPick,oldRecord
            return false
        end
        Engine:FireEvent("ROUTE_CHOICE_CHANGED",guide,group.group,found)
        return true
    end
    local oldApplies = {}
    for i, step in ipairs(guide.steps) do oldApplies[i] = Engine:IsStepApplicable(step) end
    -- Remember your place on the path you're leaving.
    if anchor then
        anchor = math.max(1, math.min(math.floor(anchor), #guide.steps + 1))
        PathPlaces(guide.id, true)[self:PathKey(guide)] = { step = anchor }
    end

    SavedChoices(guide.id, true)[group.group] = found

    if anchor then
        local target = self:PlaceOnNewPath(guide, oldApplies, anchor, self:GetPathPlace(guide))
        cdb.guideProgress = type(cdb.guideProgress) == "table" and cdb.guideProgress or {}
        cdb.guideProgress[guide.id] = target
    end
    -- Re-check the route for this character: steps may have appeared or gone.
    if isActive then
        local focus = tonumber(cdb.stepIndex)
        local focusStep = focus and guide.steps[focus]
        if Engine.holdFocus and focusStep and Engine:IsStepApplicable(focusStep) then
            -- A step you picked by hand that's still on the route keeps focus.
            Engine:RefreshPassedPoint(guide)
            Engine:FireEvent("STEP_CHANGED", guide, focusStep, focus)
        else
            Engine:SelectGuide(guide.id)
        end
    end
    Engine:FireEvent("ROUTE_CHOICE_CHANGED", guide, group.group, found)
    return true
end

-- Does the step's choice match what this character picked? An option id
-- that isn't in any group of its guide always shows (so a typo hides nothing).
function Branches:ChoiceApplies(value, guide, proposed)
    if not self:GuideHasChoices(guide) then return true end
    -- A scalar is the common case. An unknown option remains visible.
    -- A proposed pick still has to name an actual option in its group.
    if type(value) ~= "table" then
        local known=false
        for _, group in ipairs(guide.choices) do
            local proposal=proposed and proposed[group.group]
            if not proposal and value~=nil and self:GetChoice(guide,group)==value then return true end
            for _, option in ipairs(group.options or {}) do
                if option.id==value and value~=nil then
                    if proposal==value then return true end
                    known=true
                    break
                end
            end
        end
        return not known
    end
    local wanted = value
    local known = false
    for _, group in ipairs(guide.choices) do
        local pick = (proposed and proposed[group.group]) or self:GetChoice(guide, group)
        for _, o in ipairs(group.options or {}) do
            for _, w in ipairs(wanted) do
                if o.id == w then
                    known = true
                    if pick == w then return true end
                end
            end
        end
    end
    return not known
end

Engine:RegisterStepCondition("choice", function(value, step)
    return Branches:ChoiceApplies(value, stepGuide[step])
end)

-- Plain text for a guide's current picks: "Where to go at 20: Darkshore".
function Branches:DescribeChoices(guide)
    local lines = {}
    for i, group in ipairs(guide.choices or {}) do
        local pick = self:GetChoice(guide, group)
        local name = pick
        for _, o in ipairs(group.options or {}) do
            if o.id == pick then name = o.text or o.id end
        end
        lines[#lines + 1] = ("%d. %s: %s"):format(i, group.text or group.group or L["Choice"], tostring(name))
    end
    return lines
end

---------------------------------------------------------------------------
-- The picker: a small glass window with each choice and its options.
---------------------------------------------------------------------------
local picker, pickerRows
local function BuildPicker()
    if picker then return picker end
    if not (UIParent and Engine.CreateGlassButton and Engine.ApplyGlassStyle) then return nil end
    picker = CreateFrame("Frame", "AetherGuideRouteChoices", UIParent, "BackdropTemplate")
    picker:SetSize(340, 100)
    picker:SetPoint("CENTER")
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetToplevel(true)
    picker:EnableMouse(true)
    picker:SetMovable(true)
    picker:RegisterForDrag("LeftButton")
    picker:SetScript("OnDragStart", function(self) self:StartMoving() end)
    picker:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    picker:SetClampedToScreen(true)
    Engine.ApplyGlassStyle(picker, 0.97)
    picker:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideRouteChoices") end

    picker.title = picker:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    picker.title:SetPoint("TOPLEFT", 12, -10)
    picker.title:SetPoint("RIGHT", -40, 0)
    picker.title:SetJustifyH("LEFT")

    local close = Engine.CreateGlassButton(picker, 22, 20, "x")
    close:SetPoint("TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() picker:Hide() end)
    pickerRows = {}
    return picker
end

-- Each group's options are stacked one per row at full width, so long path
-- names ("Hillsbrad, Alterac and Arathi (fewer quests, more grinding)") fit;
-- a name too long for one line wraps onto a second.
local PICKER_W, OPTION_H, OPTION_GAP, LABEL_H = 460, 30, 4, 18
function Branches:OpenPicker(guide)
    if Engine.CampaignRouteReview and Engine.CampaignRouteReview:Handles(guide or Engine:GetActiveGuide()) then
        return Engine.CampaignRouteReview:Open(guide or Engine:GetActiveGuide())
    end
    guide = guide or Engine:GetActiveGuide()
    if not self:GuideHasChoices(guide) then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["this guide has no choices to make."])
        return
    end
    if not BuildPicker() then return end
    picker.guide = guide
    picker.title:SetText(AetherGuide:ThemeText(L["|cff66d9ffChoose your path|r  "]) .. (guide.title or ""))
    for _, row in ipairs(pickerRows) do
        row.label:Hide()
        for _, b in ipairs(row.buttons) do b:Hide() end
    end
    local y = -34
    for gi, group in ipairs(guide.choices) do
        local row = pickerRows[gi]
        if not row then
            row = { buttons = {} }
            row.label = picker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            pickerRows[gi] = row
        end
        row.label:ClearAllPoints()
        row.label:SetPoint("TOPLEFT", 14, y)
        row.label:SetText(group.text or group.group or L["Choice"])
        row.label:Show()
        y = y - LABEL_H
        local pick = self:GetChoice(guide, group)
        for oi, option in ipairs(group.options or {}) do
            local b = row.buttons[oi]
            if not b then
                b = Engine.CreateGlassButton(picker, PICKER_W - 28, OPTION_H, "")
                if type(b.label) == "table" and b.label.SetWidth then
                    b.label:SetWidth(PICKER_W - 44)
                    if b.label.SetWordWrap then b.label:SetWordWrap(true) end
                    if b.label.SetMaxLines then b.label:SetMaxLines(2) end
                end
                b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
                row.buttons[oi] = b
            end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 14, y)
            local label = option.text or option.id
            b:SetText(option.id == pick and (AetherGuide:ThemeText("|cff66ff99") .. label .. "|r") or label)
            b:SetScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(label, nil, nil, nil, nil, true)
                GameTooltip:Show()
            end)
            b:SetScript("OnClick", Engine:Guard("route choice", function()
                Branches:SetChoice(guide, group.group, option.id)
                Branches:OpenPicker(guide)
            end))
            b:Show()
            y = y - OPTION_H - OPTION_GAP
        end
        y = y - 6
    end
    picker:SetSize(PICKER_W, -y + 10)
    picker:Show()
end

---------------------------------------------------------------------------
-- Hooks: re-check on profession and reputation changes, tell the player when
-- a guide with choices is opened, a settings button, and /ag path.
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("Branches")
AetherGuide.SafeRegister(events, "SKILL_LINES_CHANGED")
AetherGuide.SafeRegister(events, "UPDATE_FACTION")
AetherGuide.SafeRegister(events, "PLAYER_LOGIN")
local recheckPending = false
events:SetScript("OnEvent", Engine:Guard("branches", function(_, event)
    profCache = nil
    if event == "PLAYER_LOGIN" or recheckPending then return end
    recheckPending = true
    local function Recheck()
        recheckPending = false
        Branches:ReadProfessions()
        local step, idx, guide = Engine:GetActiveStep()
        if guide and step and not Engine:IsStepApplicable(step) then
            Engine:SelectGuide(guide.id)
        elseif guide then
            Engine:EvaluateProgress()
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(1, Engine:Guard("branches", Recheck)) else Recheck() end
end))

local announced = {}
local function Announce(guide)
    if not Branches:GuideHasChoices(guide) or announced[guide.id] then return end
    announced[guide.id] = true
    local saved = SavedChoices(guide.id)
    if saved and next(saved) then return end -- already picked before
    local first = guide.choices[1]
    local lines = Branches:DescribeChoices(guide)
    Engine:ShowRouteNotice({
        id = "choices",
        text = (L["This route has %s. %s"]):format(#guide.choices == 1 and L["a choice"] or (#guide.choices .. " choices"),
            (lines[1] or ""):gsub("^1%. ", "") .. (#lines > 1 and ", ..." or "")),
        buttons = {
            { text = L["Keep"], fn = function() SavedChoices(guide.id, true)[first.group] = Branches:GetChoice(guide, first) end },
            { text = L["Change"], fn = function() Branches:OpenPicker(guide) end },
        },
    })
end
Engine:RegisterCallback("STEP_CHANGED", function(guide) if guide then Announce(guide) end end)

-- A "Path" button in the dashboard's settings (Quests), shown when the
-- guide has choices.
if Engine.RegisterSettingAction then
    Engine:RegisterSettingAction({ id = "path", section = "quests", label = "Route choices",
        tooltip = "Pick which way this route goes where it offers a choice.", button = "Path",
        shown = function() return Branches:GuideHasChoices(Engine:GetActiveGuide()) end,
        run = function() Branches:OpenPicker() end })
end

Engine:RegisterSlash("path", function(rest)
    local guide = Engine:GetActiveGuide()
    if not Branches:GuideHasChoices(guide) then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["this guide has no choices to make."])
        return
    end
    local g, o = rest:match("^(%S+)%s+(%S+)")
    if g then
        local changed,why=Branches:SetChoice(guide,g,o)
        if why=="preview" then return end
        if changed then
            AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["path changed."])
        else
            AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["no such choice. Type /ag path to see them."])
        end
        return
    end
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide|r ") .. L["route choices for "] .. (guide.title or guide.id) .. ":")
    for _, line in ipairs(Branches:DescribeChoices(guide)) do AetherGuide.Out("  " .. line) end
    Branches:OpenPicker(guide)
end, "pick your path where the route branches")
