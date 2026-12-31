-- Session-only diagnostics. The clock starts when Registry.lua is executed.
-- Store neither personal information nor a timer history in SavedVariables.
local E=AetherGuide
local S={events={},order={},state="loading"}
E.Startup=S
local function clock()
    if not debugprofilestop or not E.coreStartedAt then return end
    local ok,ms=pcall(debugprofilestop)
    if ok and type(ms)=="number" and ms>=E.coreStartedAt then return ms-E.coreStartedAt end
end

function S:Mark(name,id,index)
    if self.events[name] then return end
    local entry={stage=name,ms=clock(),guide=id,index=index}
    self.events[name]=entry
    self.order[#self.order+1]=entry
end

function S:Tracker(g,s,i)
    if not self.events.tracker and g and s and s.action then
        self.rendered={guide=g.id,index=i,quest=s.questId,action=s.action,ms=clock()}
        if self.events.objective then self:Observe() end
    end
end

function S:Observe()
    if E.saveBlocked then self.state="blocked";return end
    local step,index,g=E:GetActiveStep()
    if not g then
        self.state=E.reviewGuide and "review" or (E.JourneyState:IsStopped() and "stopped")
            or (AetherGuideCharDB.activeGuideId and (self.waiting and "deferred" or "missing")) or "idle"
        return
    end
    self:Mark("chapter",g.id,index)
    if not step then self.state="finished";return end
    local p=E.JourneyState:Current()
    if not p or p.guide~=g.id or p.index~=index or p.quest~=step.questId or p.action~=step.action then
        self.state="checking";return
    end
    self.state="ready"
    self:Mark("objective",g.id,index)
    local t=self.rendered
    if t and t.guide==g.id and t.index==index and t.action==step.action and t.quest==step.questId then
        self:Mark("tracker",g.id,index)
        self.rendered=nil
    end
    local own=E.lastNativeWaypoint
    local pointOK,map,x,y=pcall(E.GetStepPoint,E,step)
    if pointOK and own and map and own.map==map and own.x==x and own.y==y and C_Map and C_Map.GetUserWaypoint then
        local ok,confirmed=pcall(function()
            local pt=C_Map.GetUserWaypoint()
            return pt and pt.uiMapID==map and pt.position
                and math.abs(pt.position.x-x)<0.000001 and math.abs(pt.position.y-y)<0.000001
        end)
        if ok and confirmed then self:Mark("waypoint",g.id,index) end
    end
end

function S:Summary()
    local fields={"Campaign 4",self.state}
    for _,name in ipairs({"core","chapter","objective","tracker","waypoint","optional"}) do
        local e=self.events[name]
        fields[#fields+1]=name.."="..(not e and "-" or (e.ms and ("%.2fms"):format(e.ms) or "?"))
    end
    return table.concat(fields,"  ")
end

-- Reacquire the exact saved chapter after combat or a player-requested retry.
-- Never reselect a route, reset an anchor or start a different attempt here.
function S:Retry()
    if E.FoundationRecovery and E.FoundationRecovery.closed then return false,"closed" end
    local c=AetherGuideCharDB
    if E.saveBlocked or not c or not c.activeGuideId or E.JourneyState:IsStopped() then return false,"inactive" end
    if E:GetActiveGuide() then return false,"active" end
    local id,index,cp,rev=c.activeGuideId,c.stepIndex,c.journeyCheckpoint,E.JourneyState.revision
    local function current()
        return not E.saveBlocked and c==AetherGuideCharDB and c.activeGuideId==id and c.stepIndex==index
            and c.journeyCheckpoint==cp and E.JourneyState.revision==rev and not E.JourneyState:IsStopped()
    end
    local function resume()
        S.waiting=nil
        if not current() then S:Observe();return end
        if E.LoadCampaignCatalog then E:LoadCampaignCatalog() end
        if E.Chapters:Info(id) then E:LoadChapter(id,true)
        elseif E.EnsureGuideLoaded then E:EnsureGuideLoaded(id) end
        if not current() then S:Observe();return end
        local g=E:GetGuide(id)
        if not g then S.state="missing";return end
        local s=g.steps[index]
        if not s or not E.JourneyState:CheckResume(g) or E:FindApplicableStep(g,index,1)~=index then
            E.reviewGuide=id
            S.state="review"
            E:ClearOwnedWaypoint()
            return
        end
        E.reviewGuide=nil
        E:RefreshPassedPoint(g)
        local step=E:GetActiveStep()
        E:SetWaypoint(step)
        E:FireEvent("STEP_CHANGED",g,step,index)
        E:EvaluateProgress()
        S:Observe()
    end
    if InCombatLockdown and InCombatLockdown() then
        local _,why=E:OutOfCombat("startupChapter",resume)
        self.waiting=why=="queued" or why=="replaced"
        self.state=self.waiting and "deferred" or "retry"
        return self.waiting,why
    end
    E:CancelCombatWait("startupChapter")
    resume()
    return self.state=="ready",self.state
end
E:RegisterCallback("STEP_CHANGED",function()
    if S.waiting then E:CancelCombatWait("startupChapter"); S.waiting=nil end
end)
