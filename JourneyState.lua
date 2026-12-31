-- Character-local progress receipts and the compact published objective.
-- No route rows, live guide references or UI frames are kept in SavedVariables.
local E = AetherGuide
local J = { revision = 0, seen = {}, duplicates = 0 }
E.JourneyState = J
local L = E.L or setmetatable({}, {__index=function(_,key) return key end})

local function validId(value)
    local id = tonumber(E.Plain(value))
    if id and id > 0 and id < 2147483648 and id == math.floor(id) then return id end
end

-- Capture the original pickup before progress can consume the last step
-- and unload its guide. The event hub isolates this optional listener.
E:OnGameEvent("QUEST_ACCEPTED","CampaignEvidence",function(_,first,second)
    local W=E.CampaignEvidence
    if not W then return end
    local q=validId(second)
    if second==nil then q=validId(first) end
    if W.targets[q] then W:Accepted(q) end
end)
E:OnGameEvent("QUEST_LOG_UPDATE","CampaignEvidence",function()
    if E.CampaignEvidence then E.CampaignEvidence:Reconcile() end
end)
E:OnGameEvent("QUEST_REMOVED","CampaignEvidence",function(_,q)
    local id=validId(q)
    if id and E.CampaignEvidence then
        E.CampaignEvidence:Cancel(id)
        if E.CampaignField then E.CampaignField:Removed(id) end
    end
end)

-- Record the incoming signal before Core can turn the current chapter
-- into the next one. The field observer has no effect on game receipts.
E:OnGameEvent("PLAYER_LEVEL_UP","CampaignField",function(_,n)
    if E.CampaignField then E.CampaignField:LevelEvent(n) end
end)
E:OnGameEvent("QUEST_TURNED_IN","CampaignField",function(_,q)
    if E.CampaignEvidence then E.CampaignEvidence:Cancel(validId(q)) end
    if E.CampaignField then E.CampaignField:HandIn(q) end
end)

-- This runs once at the game event hub, before the engine, summaries,
-- timers and counters can independently observe the same notification.
function J:Observe(event, first, second)
    local c = AetherGuideCharDB
    if not c then return true end
    if self.character ~= c then
        self.character, self.seen, self.plan = c, {}, nil
        if type(c.journeyReceipts) == "table" then
            for _, id in ipairs(c.journeyReceipts) do self.seen[id] = true end
        end
        self.revision = self.revision + 1
    end
    if event == "QUEST_ACCEPTED" then
        local q = validId(second) or validId(first)
        if q and self.seen[q] and C_QuestLog and C_QuestLog.IsOnQuest and E.Plain(C_QuestLog.IsOnQuest(q)) == true then
            self.seen[q], E.completedQuests[q] = nil, nil
            local saved = c.journeyReceipts or {}
            for i=#saved,1,-1 do if saved[i]==q then table.remove(saved,i) end end
        end
    elseif event == "QUEST_TURNED_IN" then
        local q = validId(first)
        if not q then return false end
        if self.seen[q] then
            self.duplicates = self.duplicates + 1
            return false
        end
        self.seen[q] = true
        local recent = c.journeyReceipts or {}
        recent[#recent+1] = q
        if #recent > 32 then table.remove(recent,1) end
        c.journeyReceipts = recent
        -- A later log refresh may still describe the previous snapshot.
        E.completedQuests[q] = true
    end
    return true
end

function J:IsStopped()
    local c = AetherGuideCharDB
    if not c or c.activeGuideId then return false end
    local h = c.checkpoints
    return c.journeyStopped == true or (type(h)=="table" and type(h[#h])=="table" and h[#h].cleared==true)
end

-- A stored position is only useful if its authored row still matches.
-- A virtual travel/level stop may temporarily replace the displayed step.
local function identity(step,guide,index)
    if not step or not E.StableStepIdentity then return end
    local ok,value=pcall(E.RouteStepIdentity,E,guide,index)
    if ok and type(value)=="string" then return value end
end
function J:IsOnHold()
    local c=AetherGuideCharDB
    return self:IsStopped() or E.reviewGuide~=nil or
        (c and c.activeGuideId~=nil and not E:GetActiveGuide())
end

function J:CheckResume(guide)
    local c=AetherGuideCharDB
    local cp=c.journeyCheckpoint
    if guide and E.Chapters and E.Chapters:Info(guide.id) and
        (c.stepIndex>#guide.steps+1 or (c.guideProgress[guide.id] or 1)>#guide.steps+1) then return false end
    if not guide or not cp or cp.guide~=guide.id then return true end
    if cp.branch and E.Branches and cp.branch~=E.Branches:PathKey(guide) then return false end
    local row=guide.steps[cp.index]
    if cp.index~=c.stepIndex or cp.index>#guide.steps+1 then return false end
    if cp.identity and identity(row,guide,cp.index)~=cp.identity then return false end
    if cp.authoredQuest and (not row or row.questId~=cp.authoredQuest) then return false end
    if cp.authoredAction and (not row or row.action~=cp.authoredAction) then return false end
    if cp.finished and cp.index~=#guide.steps+1 then return false end
    if cp.stepId and E.GuideReliability then
        if E.GuideReliability.FindStep(guide,"id:"..cp.stepId)~=cp.index then return false end
    end
    return true
end

function J:Publish(guide, step, index)
    local c = AetherGuideCharDB
    if not c then return end
    if guide and (guide.id ~= c.activeGuideId or index ~= c.stepIndex or E.reviewGuide==guide.id) then return end
    self.revision = self.revision+1
    if not guide then
        self.plan = nil
        if not c.activeGuideId then c.journeyStopped = true end
        return
    end
    c.journeyStopped = nil
    local row=guide.steps[index]
    local point = {
        guide = guide.id, index = index, anchor = c.guideProgress[guide.id],
        action = step and step.action, quest = step and step.questId, choice = step and step.choice,
        stepId = row and row.stepId, edition = guide.version or guide.revision,
        authoredQuest=row and row.questId, authoredAction=row and row.action,
        identity=identity(row,guide,index), finished=index==#guide.steps+1,
        branch=E.CampaignRouteReview and E.Branches:GuideHasChoices(guide) and E.Branches:PathKey(guide) or nil,
    }
    c.journeyCheckpoint = point
    self.plan = {revision=self.revision, guide=guide.id, index=index, action=point.action,
        quest=point.quest, anchor=point.anchor, map=step and step.zoneMapId,
        x=step and step.x, y=step and step.y}
end

-- Avoid exposing a mutable reference to the character's checkpoint.
function J:Current()
    if self.plan then
        local result = {}
        for k,v in pairs(self.plan) do result[k]=v end
        return result
    end
end

E:RegisterCallback("STEP_CHANGED",function(g,s,i)
    J:Publish(g,s,i)
    if E.RuntimeHealth then E.RuntimeHealth:Publish(J.revision) end
end,"Core")
E:RegisterCallback("GUIDE_COMPLETED",function(g)
    if g and AetherGuideCharDB.activeGuideId==g.id then J:Publish(g,nil,#g.steps+1) end
end)

-- Existing legacy reward flags are descriptive, never sufficient permission.
function J:ChooseReward(step, count)
    local db = AetherGuideDB
    if db.rewardReviewPending then
        db.rewardReviewPending = false
        E:Print(L["Reward selection is now manual. Use /ag rewards to opt in to automatic choices."])
    end
    if not GetQuestItemLink then return end
    local links = {}
    for i=1,count do
        links[i] = GetQuestItemLink("choice",i)
        if not links[i] or (GetItemInfo and not GetItemInfo(links[i])) then return end
    end
    local suggested = E:GetRewardChoice(step,count)
    local scored = E.PickBestReward and E:PickBestReward(count)
    local pick = suggested or scored
    if type(pick)~="number" or not links[pick] then return end
    local conflict = suggested and scored and suggested~=scored
    if not conflict and db.autoPickReward==true and db.rewardConsent==true and scored then
        return pick
    end
    if conflict then
        E:Print(L["Guide and equipment advice differ. Check the rewards before choosing."])
    elseif suggested then
        E:Print(L["The guide recommends %s."]:format(links[pick]))
    else
        E:Print(L["Your rules, class or sale value favor %s."]:format(links[pick]))
    end
end
