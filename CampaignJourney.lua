-- Campaign 1. Views read the character's existing plan. Only SelectGuide and
-- the core evaluator publish progress. No separate quest credit or route save.
local E=AetherGuide
local J={}
E.CampaignJourney=J

local sources={
    {1429,"Human","Alliance","alliance_elwynn"},
    {1426,"Dwarf Gnome","Alliance","alliance_dunmorogh"},
    {1438,"NightElf","Alliance","alliance_teldrassil"},
    {1411,"Orc Troll","Horde","horde_durotar"},
    {1412,"Tauren","Horde","horde_mulgore"},
    {1420,"Scourge Undead","Horde","horde_tirisfal"},
    {2521,"Skyborne","Alliance","skyborne_zephras_alliance"},
    {2521,"Skyborne","Horde","skyborne_zephras_horde"},
}
local starters={}
for _,r in ipairs(sources) do
    r.id="starter_"..r[4].."_1_12"
    starters[r.id]=r
end

local function level()
    return math.max(tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 0,E.knownLevel or 0)
end
local function combat() return InCombatLockdown and InCombatLockdown() end
local function live()
    return not E.saveBlocked and AetherGuideCharDB and not (E.FoundationRecovery and E.FoundationRecovery.closed)
end
local function applicable(g,i)
    return E:IsStepApplicable(g.steps[i]) and not E:IsStepSkipped(g.id,i)
end
local function held(q)
    return q and C_QuestLog and E.StepChecks.IsOnQuest(q)
end
local function eligible(g)
    local _,_,faction=E.StepChecks.PlayerIdentity()
    return g and (g.faction=="Both" or g.faction==faction)
end
local function chapter(id)
    return E.Chapters and E.Chapters:Info(id)
end
function J:IsStarter(g) return g and starters[g.id]~=nil end
-- A late start is still useful for an individual investigation.
function J:ReviewStart(g,i,map)
    local home=g and starters[g.id]
    if not home or level()~=1 or i~=1 then return false,"Start at level 1 on the first starter task." end
    local class,race,side=E.StepChecks.PlayerIdentity()
    if not class or not race or side~=home[3] then return false,"Check the character and faction." end
    local match=false
    for token in home[2]:gmatch("%S+") do
        if E.StepChecks.MatchesFilter(token,race) then match=true end
    end
    if not match or map~=home[1] then return false,"Check the starter race and starting area." end
    if not g.steps[i] or not E:IsStepApplicable(g.steps[i]) or E:IsStepSkipped(g.id,i) then
        return false,"Verify the first eligible action."
    end
    return true,"Level 1, first task and starter identity match."
end
function J:Managed(g)
    return g and (starters[g.id] or chapter(g.id)) and true or false
end

-- Never infer a hand-in from a full item count. Only the personal quest log
-- and confirmed history can move the entry past an authored quest row.
local function satisfied(g,i)
    local s=g.steps[i]
    local q=s.questId
    if not q then return false end
    if E:IsQuestDone(q) then return true end
    if s.action=="ACCEPT" then return held(q) end
    if s.action=="COMPLETE" and held(q) then
        return E.StepChecks.IsStepComplete(s,i,g)
    end
    return false
end

function J:Entry(g,from,omit)
    if not eligible(g) then return nil,"faction" end
    if from>#g.steps+1 then return nil,"review" end
    if from==#g.steps+1 then return nil,"exhausted" end
    if not (C_QuestLog and C_QuestLog.IsOnQuest) then return nil,"log" end
    for i=from,#g.steps do
        local s=g.steps[i]
        if not (omit and omit[i]) and applicable(g,i) and not satisfied(g,i) then
            if s.action=="ACCEPT" then
                local state=E:QuestAvailability(s,g)
                if state~="ok" then return nil,"prerequisite",s.questId,i end
            elseif s.questId and (s.action=="TURNIN" or s.action=="COMPLETE") and not held(s.questId) then
                return nil,"pickup",s.questId,i
            end
            return i
        end
    end
    return nil,"review"
end

-- A map can disambiguate an unfamiliar race. Zephras is faction-specific
-- and is offered only to a Skyborne character or on the island itself.
function J:HomeMap()
    local _,race,faction=E.StepChecks.PlayerIdentity()
    if not race or not faction then return end
    for _,r in ipairs(sources) do
        if r[3]==faction then
            for token in r[2]:gmatch("%S+") do
                if E.StepChecks.MatchesFilter(token,race) then return r[1] end
            end
        end
    end
end
function J:Starter()
    if not live() or AetherGuideCharDB.activeGuideId or E.JourneyState:IsStopped() then return end
    local n=level()
    if n<1 or n>=12 then return end
    local class,race,faction=E.StepChecks.PlayerIdentity()
    if not (class and race and faction) then return end
    local map=C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
    local home,zone
    for _,r in ipairs(sources) do
        if r[3]==faction then
            if r[1]==map then zone=r end
            for token in r[2]:gmatch("%S+") do
                if E.StepChecks.MatchesFilter(token,race) then home=r end
            end
        end
    end
    local pick=home and home[1]==2521 and home or zone or home
    local g=pick and E:GetGuide(pick.id)
    if not g or not eligible(g) then return end
    return g,map
end

function J:Preview()
    local g,map=self:Starter()
    if not g then return end
    local c=AetherGuideCharDB
    local saved=c.guideProgress[g.id]
    local from=saved or 1
    local why=saved and "Saved position" or "Starting area"
    -- For a character already questing here, offer a local, held objective.
    -- A voluntary start there leaves the preceding rows uncredited.
    if not saved then
        for i,s in ipairs(g.steps) do
            if s.questId and (s.action=="TURNIN" or s.action=="COMPLETE") and
                s.zoneMapId==map and applicable(g,i) and held(s.questId) and not satisfied(g,i) then
                local ready=C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete
                if s.action=="COMPLETE" or (ready and E.Plain(ready(s.questId))) then
                    from,why=i,"In your quest log"
                    break
                end
            end
        end
    end
    local i,reason,q=self:Entry(g,from)
    local step=i and g.steps[i]
    return {character=c,guide=g,index=i,step=step,why=why,reason=reason,quest=q,
        level=level(),map=map,revision=E.JourneyState.revision,
        identity=step and E:StableStepIdentity(step),saved=saved}
end

function J:Start(p)
    if combat() then return false,"combat" end
    local now=self:Preview()
    if not (p and p.index and now and p.character==now.character and p.guide==now.guide
        and p.revision==now.revision and p.index==now.index and p.identity==now.identity
        and p.map==now.map and p.level==now.level and p.saved==now.saved) then return false,"review" end
    return E:SelectGuide(p.guide.id,p.index)
end

-- Group the uninterrupted work in one named area. Do not bridge a route
-- choice, a pickup, a turn-in, a different section or a travel instruction.
local function range(g,i)
    local s=g.steps[i]
    if not s or s.action~="COMPLETE" or not s.questId or not held(s.questId) then return end
    local ai=E.CampaignIntelligence
    if ai and (ai:Barrier(s) or ai:Block(g,i)) then return end
    local function matches(j)
        local v=g.steps[j]
        return v and (not ai or not ai:Barrier(v)) and v.action=="COMPLETE" and v.zoneMapId==s.zoneMapId and v.choice==s.choice
    end
    local first=i
    while first>1 and i-first<24 and not g.steps[first].section and matches(first-1) do
        first=first-1
    end
    local area=g.steps[first].section
    local last=first
    while last-first<24 and matches(last+1) and not g.steps[last+1].section do last=last+1 end
    if not area then
        -- Without an authored area, only exact coordinates establish a visit.
        if not s.x or not s.y then return end
        local function same(j) return g.steps[j].x==s.x and g.steps[j].y==s.y end
        local lo,hi=first,last
        first,last=i,i
        while first>lo and same(first-1) do first=first-1 end
        while last<hi and same(last+1) do last=last+1 end
    end
    if last>first then return first,last,area end
end
function J:KeepFocus(g,i)
    if not self:Managed(g) then return false end
    local a,b=range(g,i)
    if not a then return false end
    -- A nearer hand-in can wait while this visit still has an active task.
    for n=a,b do
        local q=g.steps[n].questId
        if n~=i and q and q~=g.steps[i].questId and held(q) and applicable(g,n) then return true end
    end
    return false
end
local function progress(s)
    local api=C_QuestLog and C_QuestLog.GetQuestObjectives
    local ok,list=pcall(api,s.questId)
    if not ok or type(list)~="table" then return "Check quest log" end
    local out={}
    for _,obj in ipairs(list) do
        local n,total=tonumber(E.Plain(obj.numFulfilled)),tonumber(E.Plain(obj.numRequired))
        local text=E.Plain(obj.text)
        if n and total and total>0 then
            out[#out+1]=n.."/"..total
        elseif E.Plain(obj.finished) then out[#out+1]="Done"
        elseif type(text)=="string" and text~="" then out[#out+1]=text end
    end
    return #out>0 and table.concat(out,", ") or "In progress"
end
function J:Visit(g,i)
    if not self:Managed(g) or not i then return end
    local a,b,area=range(g,i)
    if not a then return end
    local tasks,seen={},{}
    for j=a,b do
        local s=g.steps[j]
        local q=s.questId
        if q and not seen[q] and applicable(g,j) and held(q) and not E:IsQuestDone(q) then
            seen[q]=true
            local ready=E.StepChecks.IsStepComplete(s,j,g)
            tasks[#tasks+1]={quest=q,index=j,title=(s.note or ""):match("^([^:]+):") or E:QuestTitle(q) or "#"..q,
                status=ready and "Ready" or progress(s),ready=ready and true or false}
        end
    end
    if #tasks>=2 then return {area=area or "At this location",tasks=tasks} end
end

-- Retain the finished source while the normal Foundation loader prepares
-- the next record. A subscriber may outlive the UI which requested it.
local function belongs(g,c)
    return live() and c==AetherGuideCharDB and E:GetActiveGuide()==g
        and c.stepIndex==#g.steps+1 and c.guideProgress[g.id]==c.stepIndex
end
local function status(g,id,code,q)
    J.waiting={source=g.id,id=id,reason=code,quest=q}
    return false,id,code=="level" and q or nil,code
end
local function changed(g,index)
    local c=AetherGuideCharDB
    local old=c.routeLayouts and c.routeLayouts[g.id]
    if not old or not c.guideProgress[g.id] then return false end
    if type(old)~="table" or index>#g.steps+1 then return true end
    if index==#g.steps+1 then return index~=#old+1 end
    return old[index]~=E:RouteLayoutOf(g)[index]
end

function J:Continue(g)
    local c=AetherGuideCharDB
    if not belongs(g,c) then return false end
    if self.pending then return false,self.pending.id,nil,"loading" end
    local id=g.nextGuideId
    local seen={[g.id]=true}
    while id do
        if seen[id] or not eligible(g) then return status(g,id,"review") end
        seen[id]=true
        if combat() then return status(g,id,"combat") end
        if E:IsPaused() or E.reviewGuide then return status(g,id,"review") end
        local info=chapter(id)
        local dest=E:GetGuide(id)
        if not info or info.state=="failed" then return status(g,id,"missing") end
        local target=E:CampaignEntryTarget(dest or (E.CampaignDestination and E:CampaignDestination(id)))
        if target then return status(g,id,"level",target) end
        if not dest then
            local request={id=id,source=g.id}
            local function ready(ok)
                if J.pending~=request then return end
                J.pending=nil
                if not belongs(g,c) or g.nextGuideId~=request.first then return end
                if not ok or not E:GetGuide(request.id) then
                    status(g,request.id,"missing")
                else
                    J:Continue(g)
                end
                J:Refresh()
            end
            request.first=g.nextGuideId
            local queued,_,ticket=E:QueueChapter(id,ready,false)
            if not queued then return status(g,id,"busy") end
            request.ticket=ticket
            self.pending=request
            return status(g,id,"loading")
        end
        if not eligible(dest) or dest.faction~=g.faction or changed(dest,c.guideProgress[id] or 1) then
            return status(g,id,"review")
        end
        local i,why,q,blocked=self:Entry(dest,c.guideProgress[id] or 1)
        if i then
            if not belongs(g,c) then return false end
            -- Resolve before publishing. Never flash row 1 while evaluating
            -- a saved branch or a personal quest already handed in.
            local ok=E:SelectGuide(id,i,true)
            if ok then return true end
            return status(g,id,"review")
        elseif why=="exhausted" then
            id=dest.nextGuideId
        else
            status(g,id,why,q)
            self.waiting.index=blocked
            return false,id,nil,why
        end
    end
    self.waiting=nil
    return false
end

-- Preview an optional locked pickup at a chapter boundary. Use the same
-- dependency closure as Skip and Undo. Never skip a required dependency.
function J:Deferral(g)
    if E.LevelingProfiles and E:IsHardcoreProfile() then return end
    local c,w=AetherGuideCharDB,self.waiting
    if not (w and w.source==g.id and w.index and belongs(g,c) and E.SkipChain) then return end
    local dest=E:GetGuide(w.id)
    if not dest or not eligible(dest) or E:CampaignEntryTarget(dest) then return end
    local from=c.guideProgress[w.id] or 1
    local index,reason,q,i=self:Entry(dest,from)
    if index or reason~="prerequisite" or q~=w.quest or i~=w.index or changed(dest,from) then return end
    local s=dest.steps[i]
    if not s.optional then return end
    local plan=E.SkipChain:Plan(dest,i)
    if not plan then return end
    local omit={[i]=true}
    local safe=true
    for _,j in ipairs(plan.steps) do
        omit[j]=true
        if not dest.steps[j].optional or held(dest.steps[j].questId) then safe=false end
    end
    local nextIndex,why,need=self:Entry(dest,i+1,omit)
    local signature=table.concat({w.id,i,q,table.concat(plan.steps,","),nextIndex or 0,
        nextIndex and E:StableStepIdentity(dest.steps[nextIndex]) or "",E:StableStepIdentity(s)},"/")
    return {guide=dest,step=s,index=i,plan=plan,allowed=safe and nextIndex~=nil,
        nextIndex=nextIndex,why=why,need=need,signature=signature}
end

function J:Defer(g,p)
    if not live() or combat() or E.publishingStep or E:IsPaused() then return false end
    local now=self:Deferral(g)
    if not (now and now.allowed and p and p.signature==now.signature and now.guide==p.guide) then return false end
    local id=now.guide.id
    local c=AetherGuideCharDB
    local handled,plan=E.SkipChain:BeforeSkip(now.step,now.index,now.guide)
    if handled then return false end
    c.skippedSteps[id]=c.skippedSteps[id] or {}
    c.skippedSteps[id][now.index]=true
    if not E:SelectGuide(id,now.nextIndex,true) then
        E:UnskipStep(id,now.index)
        return false
    end
    E.lastSkipped={guide=id,idx=now.index}
    E:FireEvent("CAMPAIGN_MANUAL",now.guide,now.index,"defer",nil,plan and plan.steps)
    E.SkipChain:AfterSkip(now.guide,now.index,plan)
    return true
end

E:RegisterCallback("STEP_CHANGED",function()
    local request=J.pending
    J.pending,J.waiting=nil,nil
    if request then E:CancelLoad(request.ticket) end
end,"Core")

local function name(g)
    return g.shortTitle or g.title or g.id
end
local function label(id)
    local d=E:GetGuide(id) or (E.CampaignDestination and E:CampaignDestination(id))
    return d and name(d) or id
end
local function describe(s)
    if s.note and s.note~="" then return s.note end
    return (s.action or "").." "..(s.questId and (E:QuestTitle(s.questId) or "#"..s.questId) or "")
end
local function location(s)
    if not (s.zoneMapId and s.x and s.y) then return end
    local info=C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(s.zoneMapId)
    return ("%s  %.1f, %.1f"):format(info and info.name or "Map "..s.zoneMapId,s.x,s.y)
end
local reasons={
    combat="Finish combat, then continue.",
    level="Reach the entry level before continuing.",
    loading="Preparing the next chapter. Your place is saved.",
    busy="The loader is busy. Try again shortly.",
    log="Wait for the quest log, then refresh.",
    review="Review the saved position and route choice before continuing.",
    missing="Check the matching content pack and reload.",
    pickup="Check the required quest in your log.",
    prerequisite="Check the required level and preceding quest.",
    exhausted="The saved route is finished.",
    faction="Check the faction of the selected guide.",
}
local function explain(code,q)
    return (reasons[code] or "Check this chapter.")..(q and "  #"..q or "")
end

function J:Rows(rows,open)
    local function row(text,fn,tip)
        rows[#rows+1]={text=text,onClick=fn,tooltip=tip}
    end
    if not live() then row("Campaign unavailable. Check your saved data.") return end
    local c=AetherGuideCharDB
    local rev=E.JourneyState.revision
    local function refresh() open("journey") end
    local function action(fn)
        return function()
            if not live() or c~=AetherGuideCharDB or rev~=E.JourneyState.revision then
                E:Print(E.L["Your route changed. Check Journey again."])
            elseif combat() then E:Print(reasons.combat);return
            else fn() end
            refresh()
        end
    end
    local s,i,g=E:GetActiveStep()
    local focus=E.ConnectedTrip and E.ConnectedTrip.focus
    local busy=focus and focus:Rows(row,open)
    if E.JourneyGoals then busy=E.JourneyGoals:Headline(row,open,busy) or busy end
    if E.ConnectedTrip and not focus then row(c.connectedTrip and "Return to your trip" or "Plan a trip",function() open("trip") end) end
    if not E.JourneyState:IsStopped() and E.CampaignRecovery and E.CampaignRecovery:Rows(row,open) then
        if E.CampaignNavigation then row("Check navigation",function() open("navigation") end) end
        if E.CampaignPlaytest then row(E.CampaignPlaytest:ReviewLabel(),function() open("playtest") end) end
        if E.CampaignField and not E.ConnectedTrip then row("Campaign field log",function() open("field") end) end
        return
    end
    if E.JourneyState:IsStopped() then
        local cp=c.journeyCheckpoint
        row("Campaign stopped")
        if cp then
            row(label(cp.guide).."  /  "..cp.index)
            row("Resume leveling",action(function()
                local ok,why=E:ResumeStoppedCampaign()
                if not ok then E:Print(explain(why)) end
            end))
        end
    elseif not g and c.activeGuideId then
        row(label(c.activeGuideId))
        row(explain(E.reviewGuide and "review" or "missing"))
        if not E.reviewGuide then row("Retry saved chapter",action(function() E.Startup:Retry() end)) end
    elseif not g then
        local p=self:Preview()
        if p then
            row(name(p.guide).."  /  Standard  /  "..(E.LevelingProfiles and E.LevelingProfiles:Current().name or "Balanced"))
            if p.step then
                row(p.why.."  /  Step "..p.index)
                row(describe(p.step))
                local loc=location(p.step)
                if loc then row(loc) end
                if p.index>1 then row("Earlier steps stay uncredited. Check the starting point before accepting.") end
                row("Next chapter  /  "..label(p.guide.nextGuideId))
                row("Start here",action(function()
                    local ok,why=self:Start(p)
                    if not ok then E:Print(explain(why)) end
                end))
            else row(explain(p.reason,p.quest)) end
        else row("Choose a chapter that fits your level and quest log.") end
        row("Compare starting points  /  /ag start",action(function() E.slashCommands.start.fn("") end))
    elseif not s and i==#g.steps+1 then
        row(name(g).."  /  Complete")
        local nextStep=E:CampaignHandoff(g)
        local w=self.waiting
        if nextStep then
            row("Next  /  "..nextStep.title)
            if nextStep.target then row(("Level %d required  /  You are %d"):format(nextStep.target,nextStep.level))
            elseif self.pending then row(reasons.loading)
            elseif not nextStep.terminal then
                if w and w.source==g.id and w.reason~="level" then
                    row(explain(w.reason,w.quest))
                    local dest=E:GetGuide(w.id)
                    local blocked=dest and w.index and dest.steps[w.index]
                    if blocked and blocked.pre then row("Prerequisites  /  "..table.concat(blocked.pre,", ")) end
                    if blocked and E.CampaignIntelligence then
                        E.CampaignIntelligence:Rows(row,dest,w.index)
                    end
                    local p=self:Deferral(g)
                    if p then
                        row(describe(p.step))
                        row(("Deferring affects %d steps and %d dependent quests."):format(#p.plan.steps+1,#p.plan.quests))
                        if p.allowed then
                            row("After deferral  /  "..describe(p.guide.steps[p.nextIndex]))
                            row("Defer optional quest  /  Undo with /ag unskip",action(function()
                                if not self:Defer(g,p) then E:Print(reasons.review) end
                            end))
                        elseif p.need then row("Also required  /  "..p.need) end
                    end
                end
                row("Continue campaign",action(function() E:ResumeCampaign(g) end))
            end
        else row("Your progress is saved. Choose your next goal when ready.") end
    elseif s then
        row(("%s  /  %d of %d"):format(name(g),i,#g.steps))
        row(describe(s))
        if s.warn then row("Warning  /  "..tostring(E.StudioDesk and E.StudioDesk.author and E.StudioDesk.author.Warning(s,E.LOCALE) or s.warn)) end
        local ai,cls=E.CampaignIntelligence,E.ClassProgression
        local trip=cls and cls:Trip()
        local blocked=ai and (ai:Managed(g) or (trip and trip.destination==g.id)) and ai:Rows(row,g,i)
        if blocked and E.CampaignChains and (blocked.code=="unknown" or blocked.code=="handin" or blocked.code=="faction") then
            row("Trace missing chain",function() E.CampaignChains:Open() end)
        end
        if blocked and blocked.code=="training" and cls then cls:TrainerRows(row,g,i) end
        if E.CampaignRecovery and s.questId and self:Managed(g) and not trip then
            row(blocked and "Review recovery options" or "Quest requirements and follow-ups",function() E.CampaignRecovery:Open() end)
        end
        if trip and trip.destination==g.id then
            row(cls:Finished() and "Class quest handed in" or "Optional class trip")
            if E.ClassMilestones and cls:Finished() then E.ClassMilestones:Rows(row,action) end
            if not blocked and not cls:Finished() then
                local lesson=cls:Tip(s)
                if lesson then row(lesson) end
            end
            row("Return to "..label(trip.id),action(function()
                if not cls:Return() then E:Print(E.L["Review your saved chapter and branch before returning."]) end
            end))
        elseif cls and self:Managed(g) then
            local tip=not blocked and cls:Tip(s)
            if tip then row(tip) end
            row("Class progression",function() cls:Open() end)
        end
        local loc
        if not blocked then
            if E.CampaignNavigation and self:Managed(g) then loc=E.CampaignNavigation:Location(s)
            else loc=location(s) end
        end
        if loc then row(loc) end
        local visit=self:Visit(g,i)
        if visit then
            row(visit.area.."  /  One visit")
            for _,t in ipairs(visit.tasks) do
                row((i==t.index and "> " or "")..t.title.."  /  "..t.status,nil,describe(g.steps[t.index]))
            end
        elseif s.action=="COMPLETE" and held(s.questId) then row(progress(s)) end
        local preview=0
        for n=i+1,math.min(#g.steps,i+32) do
            if applicable(g,n) and not satisfied(g,n) then
                row("Ahead  /  "..describe(g.steps[n]))
                preview=preview+1
                if preview==2 then break end
            end
        end
        if g.nextGuideId then row("Next chapter  /  "..label(g.nextGuideId)) end
        if not busy and not s.warn and not combat() and (not ai or ai:SuggestionsAllowed()) and not E:IsPaused() and not E.JourneyState:IsOnHold()
            and not (focus and focus:Suggestion(row,open)) and E.AdventureDirector then
            local list=E.AdventureDirector:ListIfReady()
            local top=list and list[1]
            if top and top.source~="route" and top.title then
                row("Optional  /  "..top.title,action(function()
                    local current=E.AdventureDirector:ListIfReady()
                    if current and current[1]==top then E.slashCommands.next.fn("") end
                end))
            end
        end
        row("Show route in chat",action(function() E.slashCommands.journey.fn("30") end))
        if not trip then row("Stop and keep my place",action(function() E:StopCampaign() end)) end
    end
    if E.CampaignZones and g and self:Managed(g) and not c.campaignRepair then
        row("Zone quests and coverage",function() E.CampaignZones:Open() end)
        if E.CampaignNavigation then row("Check navigation",function() open("navigation") end) end
        if E.CampaignPlaytest then row(E.CampaignPlaytest:ReviewLabel(),function() open("playtest") end) end
        if E.CampaignField and not E.ConnectedTrip then row("Campaign field log",function() open("field") end) end
        if E.CampaignReadiness then row("Campaign readiness",function() E.CampaignJourney:Open("readiness") end) end
        row("Review chapter and handoff",function() E.CampaignJourney:Open("audit") end)
    end
    if E.CampaignRouteReview and E.CampaignRouteReview:Handles(g) and not c.campaignRepair then
        row("Route choices and skips",function() E.CampaignRouteReview:Open(g) end)
    end
    local savedTrip=E.ClassProgression and E.ClassProgression:Trip()
    if savedTrip and c.activeGuideId~=savedTrip.destination then
        row("Class trip paused  /  #"..savedTrip.quest)
        row("Resume class trip",action(function()
            if E.ClassProgression:Trip()==savedTrip then E:SelectGuide(savedTrip.destination,c.guideProgress[savedTrip.destination]) end
        end))
        row("Forget class return point and keep my current guide",action(function()
            if E.ClassProgression:Trip()==savedTrip then c.adaptive.returnTo=nil end
        end))
    end
    if E.LevelingProfiles and not savedTrip then
        row("Leveling profile  /  "..E.LevelingProfiles:Current().name,function()
            E.LevelingProfiles.review=nil
            open("profiles")
        end)
    end
    row("Refresh Journey",refresh)
end

E.ActivityPages=E.ActivityPages or {}
E.ActivityPages.journey=function(_,rows,open) J:Rows(rows,open) end
local tripTitles={expeditions="Group adventures",expRaid="Encounter guidance",expJournal="Collection progress",
    expWatch="Discovery journal",expStanding="Reputation and events",expGuild="Guild requests",expShared="Shared plans",
    tripTown="Town planner",townRecipes="Recipe search",townSource="Recipe sources",
    townJournal="Zone journal",townCharacter="Character",townWorkshop="Workshop",townEconomy="Economy",
    townLedger="Character transfers",plans="Long-term plans",agenda="Commitments",outing="Shared outing",accessPlan="Raid access",pvpGoals="PvP goals",longReturn="Return review",supplyPlan="Private supplies",planReview="Goal review",planWeek="This week",planIntro="Fresh 60",
    raidVisits="Raid visits",raidCard="Raid briefing",raidBoss="Encounter plan",deskCases="Scenario tests",desk="Studio projects",deskStep="Step details",deskTest="Simulation",deskRelease="Release review",
    authorStart="New project",authorRecover="Recovery",authorPreview="Tracker preview",authorCompare="Compare edits",
    authorReference="Personal notes",authorTest="Scenario lab",authorRecording="Private timeline",libraryHome="Library shelves",
    shelf="Community Library",shelfReview="Guide review",tripLooks="Outfit sets",tripBrief="Group briefing",tripAtlas="Collections",tripVisit="Visit preview",tripWorld="Discovery",tripStanding="Reputation",
    tripSocial="Friends and party",tripGuild="Guild planner",tripRecover="Run recovery"}
function J:Open(page)
    page=page or "journey"
    if combat() then E:Print(reasons.combat);return end
    local C=E.ConceptA
    if C and C.OpenEmbedded and C.Show and E:GetSetting("conceptADashboard")~=false then
        if not C:IsShown() then C:Show() end
        return C:OpenEmbedded(page,tripTitles[page] or page=="tripCraft" and "Crafting queue" or page=="tripMarket" and "Auction comparison" or page=="tripBoss" and "Boss briefing" or page=="tripSkills" and "Profession circuit" or page=="tripFunds" and "Savings and expenses" or page=="tripRun" and "Run readiness" or page=="trip" and "Adventure plans" or page=="questChecks" and "Campaign quest checks" or page=="playtest" and "First playable review" or page=="field" and "Campaign field log" or page=="navigation" and "Campaign navigation" or page=="readiness" and "Campaign readiness" or page=="supplies" and "Project needs" or page=="chain" and "Quest chain" or page=="zoneQuests" and "Zone quests" or page=="audit" and "Chapter review" or page=="campaignRouteReview" and "Route review" or page=="repair" and "Quest recovery" or page=="profiles" and "Leveling profiles" or page=="classplan" and "Class progression" or "Journey")
    end
    if E.Adaptive then return E.Adaptive:Open(page) end
end
function J:Refresh()
    local C=E.ConceptA
    if not live() or combat() then return end
    if C and (C.embedded=="journey" or C.embedded=="readiness" or C.embedded=="supplies" or C.embedded=="trip" or C.embedded=="tripFunds" or C.embedded=="tripRun" or C.embedded=="tripSkills" or C.embedded=="tripCraft" or C.embedded=="tripMarket" or C.embedded=="tripBoss" or tripTitles[C.embedded]) and C:IsShown() and not C.inAction then
        C.embedRows=nil
        C:Render()
    elseif E.Adaptive and E.Adaptive:IsJourneyVisible() then
        E.Adaptive:Open("journey")
    end
end

local redraw=E:Coalesce("campaignJourney",function() J:Refresh() end,.15,.6,"CampaignJourney")
local function changedView()
    local C=E.ConceptA
    if (C and (C.embedded=="journey" or C.embedded=="readiness" or C.embedded=="supplies" or C.embedded=="trip" or C.embedded=="tripFunds" or C.embedded=="tripRun" or C.embedded=="tripSkills" or C.embedded=="tripCraft" or C.embedded=="tripMarket" or C.embedded=="tripBoss" or tripTitles[C.embedded]) and C:IsShown()) or
        (E.Adaptive and E.Adaptive:IsJourneyVisible()) then redraw() end
end
E:RegisterCallback("TRIP_PARTNER_CHANGED",changedView)
E:RegisterCallback("TRIP_RUN_CHANGED",changedView)
E:RegisterCallback("TRIP_MARKET_CHANGED",changedView)
E:RegisterCallback("TRIP_SOCIAL_CHANGED",changedView)
E:RegisterCallback("TRIP_ATLAS_CHANGED",changedView)
E:RegisterCallback("DISCOVERY_ADDED",changedView)
E:OnGameEvent("UPDATE_FACTION","TripStanding",changedView)
E:OnGameEvent("PLAYER_LEVEL_UP","JourneyGoals",changedView)
E:RegisterCallback("PLANS_CHANGED",changedView)
E:OnGameEvent("GUILD_ROSTER_UPDATE","TripSocial",changedView)
E:OnGameEvent("FRIENDLIST_UPDATE","TripSocial",changedView)
E:OnGameEvent("TRADE_SKILL_UPDATE","TripRecipes",changedView)
E:OnGameEvent("SKILL_LINES_CHANGED","TripSkillRefresh",changedView)
E:OnGameEvent("PLAYER_MONEY","TripBudget",function()
    if E.ConceptA then changedView() end
end)
E:OnGameEvent("BAG_UPDATE_DELAYED","CampaignSupplies",function()
    local C=E.ConceptA
    if C and (C.embedded=="journey" or C.embedded=="readiness" or C.embedded=="supplies" or C.embedded=="trip" or C.embedded=="tripFunds" or C.embedded=="tripRun" or C.embedded=="tripSkills" or C.embedded=="tripCraft" or C.embedded=="tripMarket" or C.embedded=="tripBoss" or tripTitles[C.embedded]) then changedView() end
end)
E:RegisterCallback("CRAFT_PROJECTS_CHANGED",changedView)
E:RegisterCallback("STEP_CHANGED",changedView)
E:RegisterCallback("GUIDE_COMPLETED",changedView)
E:OnGameEvent("QUEST_LOG_UPDATE","CampaignJourney",changedView)
E:OnGameEvent("PLAYER_REGEN_ENABLED","CampaignJourney",changedView)

E:RegisterNoteLine("campaignVisit",function(s,g,i)
    if not s or s.action~="COMPLETE" or not g or not i then return end
    local visit=J:Visit(g,i)
    if not visit then return end
    local ready=0
    for _,t in ipairs(visit.tasks) do if t.ready then ready=ready+1 end end
    return ("%s  /  %d of %d ready  /  /ag journey"):format(visit.area,ready,#visit.tasks)
end,18)
