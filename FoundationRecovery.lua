-- Recovery at the boundary between a committed plan and its consumers.
-- Retry drawing, never the event, quest credit, navigation or the chime.
local E=AetherGuide
local J=E.JourneyState
local R={retries=0,recovered=0,discarded=0}
E.FoundationRecovery=R

function R:Draw(owner,draw,...)
    if E.saveBlocked or self.closed then return false end
    local revision,c=J.revision,AetherGuideCharDB
    local ok,why=pcall(draw,...)
    if ok then
        if self.pending and self.pending[owner]==revision then
            self.pending[owner]=nil
            E:CancelJob("redraw:"..owner)
            self.recovered=self.recovered+1
        end
        return true
    end
    pcall(E.FeatureFailed,E,owner,why)
    if not c or J.revision~=revision or not c.activeGuideId then return false end
    self.pending=self.pending or {}
    if self.pending[owner]==revision then return false end
    local id,index=c.activeGuideId,c.stepIndex
    local key="redraw:"..owner
    E:CancelJob(key)
    self.pending[owner]=revision
    local queued=E:AddJob(key,function()
        if self.pending[owner]~=revision then return true end
        self.pending[owner]=nil
        if self.closed or c~=AetherGuideCharDB or id~=c.activeGuideId or index~=c.stepIndex
            or J.revision~=revision or J:IsOnHold() then
            self.discarded=self.discarded+1
            return true
        end
        local s,i,g=E:GetActiveStep()
        self.retries=self.retries+1
        -- A second failure propagates only to the job isolation boundary.
        draw(g,s,i)
        self.recovered=self.recovered+1
        return true
    end,{owner=owner,noCombat=true,oncePerFrame=true})
    if not queued then self.pending[owner]=nil end
    return false
end

-- A deliberate stop is distinct from a failed load and a finished chapter.
-- Retain the existing position, saved returns, branch and history verbatim.
function E:StopCampaign()
    if self.RunOwnsReturn and self:RunOwnsReturn() then return false,"run" end
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return false,"recovery" end
    if self.publishingStep then return self:DeferTransition("StopCampaign") end
    local c=AetherGuideCharDB
    if self.saveBlocked or R.closed or not c or not c.activeGuideId then return false,"inactive" end
    local cp=c.journeyCheckpoint
    if self.reviewGuide or not cp or cp.guide~=c.activeGuideId or cp.index~=c.stepIndex then
        return false,"review"
    end
    c.activeGuideId,c.journeyStopped=nil,true
    self.holdFocus,self.pickedStep=nil,nil
    self:ClearOwnedWaypoint()
    self:FireEvent("STEP_CHANGED",nil,nil,c.stepIndex)
    if self.ResetTravelHint then pcall(self.ResetTravelHint,self) end
    self.Startup:Observe()
    return true,"stopped"
end

-- Only called from the user's resume command. A missing, changed or
-- inapplicable checkpoint stays parked for review instead of being clamped.
function E:ResumeStoppedCampaign()
    if self.publishingStep then return self:DeferTransition("ResumeStoppedCampaign") end
    local c=AetherGuideCharDB
    if self.saveBlocked or R.closed or not c or not J:IsStopped() then return false,"inactive" end
    local cp=c.journeyCheckpoint
    if not cp or cp.index~=c.stepIndex then return false,"review" end
    if InCombatLockdown and InCombatLockdown() then return false,"combat" end
    local rev=J.revision
    if not self:GetGuide(cp.guide) and self.EnsureGuideLoaded then self:EnsureGuideLoaded(cp.guide) end
    local g=self:GetGuide(cp.guide)
    if not g then return false,"missing" end
    local finished=cp.finished and cp.index==#g.steps+1 and E.CampaignJourney and E.CampaignJourney:Managed(g)
    if c~=AetherGuideCharDB or c.journeyCheckpoint~=cp or not J:IsStopped() or rev~=J.revision
        or not J:CheckResume(g) or (not finished and (not g.steps[cp.index] or self:FindApplicableStep(g,cp.index,1)~=cp.index))
        or (g.experimental and not self:GetSetting("experimentalRoutes")) then return false,"review" end
    c.activeGuideId,c.journeyStopped=g.id,nil
    if finished then
        self:FireEvent("STEP_CHANGED",g,nil,cp.index)
        self:ResumeCampaign(g)
        self.Startup:Observe()
        return true,"resumed"
    end
    self:RefreshPassedPoint(g)
    local step,index=self:GetActiveStep()
    self:SetWaypoint(step)
    self:FireEvent("STEP_CHANGED",g,step,index)
    self:EvaluateProgress()
    self.Startup:Observe()
    return true,"resumed"
end

-- Any leftover timer or deferred work in this runtime belongs to the old
-- login. Real reloads get a new Lua VM and a new recovery object.
function R:Close()
    self.closed=true
    if E.RuntimeHealth then E.RuntimeHealth:Stop() end
    if E.CancelPendingLoads then E:CancelPendingLoads() end
    for _,c in pairs(E.coalesceStats or {}) do
        if c.pending then E:CancelOwnerRefreshes(c.owner) end
    end
    if E.runningJobName then E:CancelJob(E.runningJobName) end
    for _,job in ipairs(E:JobsPending()) do E:CancelJob(job.name) end
    for _,key in ipairs(E:CombatWaitingKeys()) do E:CancelCombatWait(key) end
    if E.AdventureDirector and E.AdventureDirector.Forget then E.AdventureDirector:Forget() end
end
