-- One review surface for a path change or a skip. Compare the candidate
-- with a read-only choice override, without temporarily editing character data.
local E=AetherGuide
local R={}
E.CampaignRouteReview=R
local function busy()
    return E.saveBlocked or not AetherGuideCharDB or E.publishingStep or E.reviewGuide
        or E.FoundationRecovery.closed or E.CampaignJourney.pending or E:IsPaused()
        or (InCombatLockdown and InCombatLockdown()) or E.ClassProgression:Trip()
        or AetherGuideCharDB.campaignRepair
end
function R:Handles(g)
    return g and g==E:GetActiveGuide() and (E.CampaignJourney:Managed(g)
        or (E.CampaignCatalog and E.CampaignCatalog.byId and E.CampaignCatalog.byId[g.id]~=nil))
end
local function held(q) return E.StepChecks.IsOnQuest(q) end
local function available(g,i)
    local s=g.steps[i]
    if E:IsStepSkipped(g.id,i) then return false end
    if not s.questId then return true end
    if E:IsQuestDone(s.questId) then return false end
    if s.action=="ACCEPT" and held(s.questId) then return false end
    if s.action=="COMPLETE" and held(s.questId) and E.StepChecks.IsStepComplete(s,i,g) then return false end
    return true
end
local function key(g,i)
    return g.steps[i] and E:StableStepIdentity(g.steps[i]) or "end"
end
local function begin(kind,g)
    if busy() or not R:Handles(g) then return end
    local s,i=E:GetActiveStep()
    if not i or (s and s~=g.steps[i] and not s.virtual) then return end
    local c=AetherGuideCharDB
    local anchor=c.guideProgress[g.id] or i
    local path=E.Branches:PathKey(g)
    return {kind=kind,g=g,c=c,i=i,anchor=anchor,path=path,leaving={},opening={},held={},warnings={},
        unlocks={},conflicts={},first={},before={},seen={},
        proof={kind,g.id,path,i,anchor,key(g,i),key(g,anchor),E.JourneyState.revision,
            E.LevelingProfiles:Current().name,tostring(E:IsHardcoreProfile()),UnitLevel("player") or 0}}
end
local function mark(p,i,side)
    local s=p.g.steps[i]
    local q=s.questId
    if q then
        if not p.seen[q] then
            p.seen[q]=true
            local on=held(q)
            local done=E:IsQuestDone(q)
            p.proof[#p.proof+1]=q.."="..tostring(on)..tostring(done)
            if side=="leaving" and on then p.held[#p.held+1]=q end
            if not done then p[side][#p[side]+1]=q end
        end
        if s.class and s.action=="ACCEPT" then p.unlocks[#p.unlocks+1]=q end
    end
    if s.warn or s.elite or s.risk or s.escort or s.timed or s.dungeon then
        p.warnings[#p.warnings+1]=i.."  "..tostring(s.warn or s.note or s.action)
    end
    if side=="opening" and s.action=="ACCEPT" and not held(q) and not E:IsQuestDone(q) then
        for _,other in ipairs(s.excl or {}) do
            if E:IsQuestDone(other) or held(other) then p.conflicts[#p.conflicts+1]=q.." / #"..other end
        end
    end
end
local function finish(p)
    local fields={p.target or 0,p.rejoin or 0,p.to or "-",tostring(p.blocked),p.reason or ""}
    for _,list in ipairs({fields,p.leaving,p.opening,p.held,p.warnings,p.unlocks,p.conflicts,p.steps or {}}) do
        p.proof[#p.proof+1]=table.concat(list,",")
    end
    for _,i in ipairs(p.first) do p.proof[#p.proof+1]=i.."="..key(p.g,i) end
    p.signature=table.concat(p.proof,"|")
    p.proof,p.seen=nil,nil
    return p
end
function R:Branch(g,groupKey,option)
    local p=begin("branch",g)
    if not p then return end
    local B=E.Branches
    local group
    for j,x in ipairs(g.choices or {}) do
        if x.group==groupKey or j==tonumber(groupKey) then group=x;break end
    end
    if not group then return end
    local old=B:GetChoice(g,group)
    for j,o in ipairs(group.options or {}) do
        if o.id==old then p.from=o.text or old end
        if o.id==option or tonumber(option)==j then p.option=o.id;p.label=o.text or o.id end
    end
    if not p.option or old==p.option then return end
    p.group=group.group
    local picks={[group.group]=p.option}
    p.to=B:PathKey(g,picks)
    local saved=B:GetPathPlace(g,p.to)
    local places=p.c.pathProgress and p.c.pathProgress[g.id]
    local record=places and places[p.to]
    if saved and record.identity and record.identity~=key(g,saved) then
        p.blocked=true;p.reason="The saved branch changed. Review the chapter before resuming."
    end
    p.proof[#p.proof+1]=saved or 0
    local first,after,lastDifference
    local oldQ,newQ={},{}
    for i,s in ipairs(g.steps) do
        local a,b=E:IsStepApplicable(s),E:IsStepApplicable(s,g,picks)
        if a and s.questId then oldQ[s.questId]=true end
        if b and s.questId then newQ[s.questId]=true end
        if a~=b then lastDifference=i end
        if a and i>=p.i and #p.before<3 and available(g,i) then p.before[#p.before+1]=i end
        if b and not a and i>=(saved or 1) and not first and available(g,i) then first=i end
        if b and i>=(saved or p.anchor) and not after and available(g,i) then after=i end
    end
    for i,s in ipairs(g.steps) do
        local a,b=E:IsStepApplicable(s),E:IsStepApplicable(s,g,picks)
        if a~=b and (not s.questId or not (oldQ[s.questId] and newQ[s.questId])) then
            mark(p,i,a and "leaving" or "opening")
        end
    end
    -- A saved position wins. Otherwise an unfinished branch-only task
    -- behind the cursor must be visited before any later common work.
    p.target=after
    if first and (not after or first<after) then p.target=first end
    if p.target then
        for i=p.target,#g.steps do
            local s=g.steps[i]
            if E:IsStepApplicable(s,g,picks) and available(g,i) then
                if #p.first<3 then p.first[#p.first+1]=i end
                if i>(lastDifference or 0) and E:IsStepApplicable(s) then p.rejoin=i;break end
            end
        end
    else p.blocked=true;p.reason="No remaining applicable step on this branch." end
    if #p.conflicts>0 then
        p.blocked=true;p.reason="A held or completed quest excludes work on this branch. Review the conflicts first."
    end
    return finish(p)
end
function R:Skip(g)
    local p=begin("skip",g)
    if not p then return end
    local s=E:GetActiveStep()
    if not s then return end
    p.steps={p.i}
    if s.virtual then
        p.to=s.key
        p.target=p.i
        p.first={p.i}
        if E:IsHardcoreProfile() then p.blocked=true;p.reason="Keep the level requirement in Hardcore." end
        return finish(p)
    end
    local plan=E.SkipChain and E.SkipChain:Plan(g,p.i)
    for _,j in ipairs(plan and plan.steps or {}) do p.steps[#p.steps+1]=j end
    local omit={}
    for _,i in ipairs(p.steps) do
        local t=g.steps[i]
        omit[i]=true
        mark(p,i,"leaving")
        p.proof[#p.proof+1]=key(g,i)
        if t.protected or (E:IsHardcoreProfile() and
            (not t.optional or E.CampaignIntelligence:Barrier(t) and (t.warn or t.class or t.escort or t.risk or t.timed or t.elite))) then
            p.blocked=true;p.reason="Protected work or an unverified Hardcore skip. Keep this objective."
        end
    end
    for i=math.min(p.i,p.anchor),#g.steps do
        if not omit[i] and E:IsStepApplicable(g.steps[i]) and available(g,i) then
            p.first[#p.first+1]=i
            if #p.first==3 then break end
        end
    end
    p.target=p.first[1]
    if E:IsHardcoreProfile() then
        local nextStep=p.target and g.steps[p.target]
        if not nextStep or nextStep.warn or nextStep.risk or nextStep.elite or nextStep.dungeon
            or E.CampaignIntelligence:Block(g,p.target) then
            p.blocked=true;p.reason="No verified continuation in this chapter."
        end
    end
    return finish(p)
end
function R:Apply(p)
    if not p or busy() or p.c~=AetherGuideCharDB then return false end
    local fresh
    if p.kind=="branch" then fresh=self:Branch(p.g,p.group,p.option)
    elseif p.kind=="skip" then fresh=self:Skip(p.g) end
    if not fresh or fresh.blocked or fresh.signature~=p.signature then return false end
    self.review=nil
    if fresh.kind=="branch" then
        return E.Branches:SetChoice(fresh.g,fresh.group,fresh.option,fresh)
    end
    E:SkipStep(fresh)
    return true
end
function R:Show(p)
    if not p then E:Print(E.L["Check Journey for an active trip, pause or objective before changing the route."]);return false end
    self.review=p
    E.CampaignJourney:Open("campaignRouteReview")
    return true
end
function R:Open(g)
    if not self:Handles(g) or busy() then return end
    self.review=nil
    E.CampaignJourney:Open("campaignRouteReview")
end
local function describe(g,i)
    local s=g.steps[i]
    return i.."  /  "..(s.questId and "#"..s.questId.."  " or "")..(s.note or s.action)
end
E.ActivityPages.campaignRouteReview=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local p=R.review
    local g=E:GetActiveGuide()
    local function cancel()
        if p~=R.review then return end
        if p and p.kind=="branch" and not busy() and p.c==AetherGuideCharDB then
            local fresh=R:Branch(g,p.group,p.option)
            if fresh and fresh.signature==p.signature then E:FireEvent("CAMPAIGN_DECLINED",g,p.i) end
        end
        R.review=nil;open("journey")
    end
    if not g or busy() or (p and p.g~=g) then
        row("Review the route again when the current action is complete.")
    elseif not p then
        for _,group in ipairs(g.choices or {}) do
            row(group.text or group.group)
            for _,o in ipairs(group.options) do
                local id,groupId=o.id,group.group
                if E.Branches:GetChoice(g,group)==id then row("Current  /  "..(o.text or id))
                else row("Compare  /  "..(o.text or id),function()
                    R.review=R:Branch(g,groupId,id)
                    open("campaignRouteReview")
                end) end
            end
        end
        if E:GetActiveStep() then row("Preview skip",function() R.review=R:Skip(g);open("campaignRouteReview") end) end
    else
        if p.kind=="branch" then
            row(p.from.."  >  "..p.label)
            row("Switching will save the previous path at step "..p.anchor..". Switch back to resume.")
            row(p.rejoin and ("Rejoin  /  "..describe(g,p.rejoin)) or ("Rejoin  /  "..(g.nextGuideId or "chapter end")))
            row("Compare available work below. Travel time and safety are unverified.")
        else
            row("Skip "..#p.steps.." step(s)  /  Restore with /ag unskip")
            row("Current  /  "..describe(g,p.i))
            if not p.target then row("This can finish the chapter.") end
        end
        if p.reason then row(p.reason) end
        for _,n in ipairs(p.before) do row("Current  /  "..describe(g,n)) end
        for _,n in ipairs(p.first) do row("Proposed  /  "..describe(g,n)) end
        local function ids(name,list)
            for i=1,#list,8 do row(name.."  /  "..table.concat(list,", ",i,math.min(#list,i+7))) end
        end
        ids("Held quests stay in your log",p.held)
        ids("Conflicts",p.conflicts)
        ids("Class pickups affected",p.unlocks)
        for _,w in ipairs(p.warnings) do row("Risk  /  "..w) end
        ids("Quests leaving the route",p.leaving)
        ids("Quests opening",p.opening)
        if not p.blocked then row(p.kind=="branch" and "Confirm path" or "Confirm skip",function()
            if R.review~=p or not R:Apply(p) then E:Print(E.L["The route changed. Preview again."]) end
            cancel()
        end) end
    end
    row("Cancel",cancel)
end
E:RegisterCallback("STEP_CHANGED",function() R.review=nil end)
