-- Merge class and campaign references by quest ID. No independent quest
-- completion flags are kept here. The class pack loads only on request.
local E=AetherGuide
local C={}
E.ClassProgression=C
local function busy()
    return E.saveBlocked or E.FoundationRecovery.closed or E.publishingStep or
        (InCombatLockdown and InCombatLockdown())
end
local function path(g) return E.Branches and E.Branches:PathKey(g) or "" end
local function profile() return E.LevelingProfiles:Current().name end
local function held(q)
    return C_QuestLog and C_QuestLog.IsOnQuest and E.Plain(C_QuestLog.IsOnQuest(q))
end
local function identify()
    local class,_,faction=E.StepChecks.PlayerIdentity()
    if class and faction then return "pack_dc_class_"..class:lower().."_"..faction:lower() end
end
local function price()
    if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceCost) then return end
    if IsTradeskillTrainer and IsTradeskillTrainer() then return end
    for i=1,math.min(500,tonumber(GetNumTrainerServices()) or 0) do
        local name,rank,category=GetTrainerServiceInfo(i)
        if name=="Lesser Heal" and tostring(rank):match("%d+")== "2" and category=="available" then
            local cost=tonumber(E.Plain(GetTrainerServiceCost(i)))
            if cost and cost>=0 then return cost end
        end
    end
end
local garments={
    [5624]={"Human","Guard Roberts"},[5621]={"NightElf","Sentinel Shaya"},[5625]={"Dwarf","Mountaineer Dolf"},
}
function C:Requirement(s)
    local info=s and garments[s.questId]
    if not info or s.action~="COMPLETE" or not held(s.questId) then return end
    local class,race=E.StepChecks.PlayerIdentity()
    if class~="PRIEST" or race~=info[1] then return end
    local ready=C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete
    if E:IsQuestDone(s.questId) or (ready and E.Plain(ready(s.questId))) then return end
    local unknown="Check your spellbook for Lesser Heal Rank 2 and Power Word: Fortitude before visiting "..info[2].."."
    if not E.AbilityCenter or (GetLocale and GetLocale()~="enUS") then return unknown end
    local ok,book=pcall(E.AbilityCenter.Known,E.AbilityCenter)
    if not ok or type(book)~="table" or #book==0 then return "Checking known ranks. Keep the quest active." end
    local rank,fort
    for _,spell in ipairs(book) do
        if spell.name=="Lesser Heal" then rank=tonumber(spell.rank) end
        if spell.name=="Power Word: Fortitude" then fort=true end
    end
    if rank==0 then return unknown end
    if not rank or rank<2 then
        local got,cost=pcall(price)
        return "Visit a Priest trainer for Lesser Heal Rank 2."..
            (got and cost and (" Available for "..cost.." copper.") or " Verify the cost at the trainer.")
    end
    if not fort then return "Check Power Word: Fortitude with your Priest trainer." end
end

-- Offer only the authored trainer and retain the quest cursor. Visiting
-- a trainer does not write TRAIN credit or trigger purchases.
function C:TrainerRows(row,g,i)
    local s=g.steps[i]
    if not s or s.questId~=5624 then return end
    local hint=self:Requirement(s)
    if not hint or not hint:find("trainer",1,true) then return end
    local home=E:GetGuide("starter_alliance_elwynn_1_12")
    for _,t in ipairs(home and home.steps or {}) do
        if t.action=="TRAIN" and t.class=="PRIEST" and t.zoneMapId==1429 then
            row(t.note)
            row(("Show trainer location  /  %.1f, %.1f"):format(t.x,t.y),function()
                if busy() or E:GetActiveStep()~=s or self:Requirement(s)~=hint then return end
                E:Print(t.note.."  /  Elwynn Forest  "..t.x..", "..t.y..". Return to Guard Roberts when trained.")
                if not E:IsHardcoreProfile() then E:SetWaypoint(t,true) end
            end)
            break
        end
    end
    if E.slashCommands.training then row("Review training prices",function() E.slashCommands.training.fn("") end) end
end

function C:Tip(s)
    if not s or not s.class or not E:IsStepApplicable(s) then return end
    local p=E.LevelingProfiles:Current()
    local q=s.questId
    if q==1598 then
        if s.action=="COMPLETE" then
            if p.duo then return "Pull one guard at a time. Check each player's Stolen Books credit before leaving." end
            if p.detail=="brief" then return "Stolen Books in the vineyard tent. Pull one guard at a time." end
            return "Find the Defias tent east of Northshire Abbey. Pull guards singly and recover the Stolen Books for your Imp."
        end
        return "The Stolen Tome unlocks your Imp. Return to Drusilla after collecting the books."
    elseif garments[q] and s.action=="COMPLETE" then
        return self:Requirement(s) or "Target "..garments[q][2]..". Cast Lesser Heal Rank 2, then Power Word: Fortitude."
    end
    local tip=E.ClassMilestones and E.ClassMilestones:Tip(s,p)
    if tip then return tip end
    if p.detail=="detailed" and s.action=="ACCEPT" then return "Class quest. Check requirements in Journey before leaving the area." end
end

function C:Trip()
    local c=AetherGuideCharDB
    local r=c and type(c.adaptive)=="table" and c.adaptive.returnTo
    return type(r)=="table" and r.classTrip and r or nil
end
function C:Finished()
    local r=self:Trip()
    return r and AetherGuideCharDB.activeGuideId==r.destination and E:IsQuestDone(r.quest)
end
function C:Plan(g)
    if not E.CampaignIntelligence:Managed(g) then return end
    local id=identify()
    local guide=id and E:GetGuide(id)
    if not guide then return end
    local class,_,side=E.StepChecks.PlayerIdentity()
    if guide.class~=class or guide.faction~=side or guide.kind~="class" then return end
    local authored,last,seen={},{},{}
    for i,s in ipairs(g.steps) do
        if s.questId and E:IsStepApplicable(s) then
            authored[s.questId]=authored[s.questId] or i
            last[s.questId]=i
        end
    end
    -- Several starting areas offer the same Imp unlock. Prefer a held
    -- quest or the local campaign copy. Do not manufacture sibling credit.
    local imp={[1598]=true,[1599]=true,[1470]=true,[1485]=true}
    local preferred,rank,unlocked=nil,0,false
    if class=="WARLOCK" then
        local area=E.CampaignJourney:HomeMap()
        for _,s in ipairs(guide.steps) do
            local q=s.questId
            if s.action=="ACCEPT" and imp[q] and E:IsStepApplicable(s) then
                if E:IsQuestDone(q) then unlocked=true end
                local score=held(q) and 4 or authored[q] and 3 or s.zoneMapId==area and 2 or 0
                if score>rank then preferred,rank=q,score end
            end
        end
    end
    local list={}
    local gate=1
    for i,s in ipairs(guide.steps) do
        if s.action=="GRIND" then gate=tonumber(s.level) or gate end
        local q=s.questId
        if q and s.action=="ACCEPT" and not seen[q] and not E:IsQuestDone(q) and E:IsStepApplicable(s)
            and (not imp[q] or (preferred==q and not unlocked) or held(q))
            and not E:IsStepSkipped(guide.id,i) then
            seen[q]=true
            local n=i
            if held(q) then
                for k=i+1,#guide.steps do
                    local nextStep=guide.steps[k]
                    if nextStep.questId==q and E:IsStepApplicable(nextStep) and not E:IsStepSkipped(guide.id,k)
                        and not E.StepChecks.IsStepComplete(nextStep,k,guide) then n=k;break end
                end
            end
            local b=E.CampaignIntelligence:Block(guide,n)
            local min=math.max(gate,tonumber(s.minLevel) or 1)
            if not held(q) and min>(UnitLevel("player") or 0) then b={text="Reach level "..min.." first."} end
            local missed=authored[q] and g.id==AetherGuideCharDB.activeGuideId
                and last[q]<(AetherGuideCharDB.guideProgress[g.id] or 1)
                and not E:IsStepSkipped(g.id,authored[q])
            list[#list+1]={quest=q,guide=guide,index=n,source=authored[q],missed=missed,block=b,
                active=held(q) and true or false,step=guide.steps[n]}
        end
    end
    table.sort(list,function(a,b)
        if a.active~=b.active then return a.active end
        if (not a.block)~=(not b.block) then return not a.block end
        return a.index<b.index
    end)
    return list
end

function C:Preview(q)
    local s,i,g=E:GetActiveStep()
    local c=AetherGuideCharDB
    if not s or not g or not g.steps[i] or not c or c.campaignRepair or self:Trip() or (c.adaptive and (type(c.adaptive)~="table" or c.adaptive.returnTo))
        or E.CampaignJourney.pending or s~=g.steps[i]
        or E:IsPaused() or E.CampaignIntelligence:Block(g,i) then return end
    for _,entry in ipairs(self:Plan(g) or {}) do
        if entry.quest==q and (not entry.source or entry.missed) and not entry.block then
            if E:IsStepSkipped(entry.guide.id,entry.index) then return end
            local where=entry.guide.id
            local risk=E.ClassMilestones and E.ClassMilestones:Risk(entry.guide,q) or entry.step.warn
            if E:IsHardcoreProfile() and (risk or entry.step.dungeon or entry.step.elite) then return end
            return {character=c,source=g,sourceIndex=i,anchor=c.guideProgress[g.id],step=entry.step,
                quest=q,target=where,index=entry.index,risk=risk,revision=E.JourneyState.revision,
                srcKey=E:StableStepIdentity(g.steps[i]),dstKey=E:StableStepIdentity(entry.step),
                path=path(g),profile=profile()}
        end
    end
end
function C:Start(p)
    if not p or busy() or p.character~=AetherGuideCharDB then return false end
    local fresh=self:Preview(p.quest)
    if not fresh then return false end
    for _,key in ipairs({"source","sourceIndex","anchor","index","target","revision","srcKey","dstKey","path","profile","risk"}) do
        if p[key]~=fresh[key] then return false end
    end
    local c=AetherGuideCharDB
    c.adaptive=c.adaptive or {}
    c.adaptive.returnTo={id=p.source.id,index=p.sourceIndex,anchor=p.anchor,identity=p.srcKey,
        branch=p.path,profile=p.profile,classTrip=true,destination=p.target,quest=p.quest}
    if E:SelectGuide(p.target,p.index) then return true end
    c.adaptive.returnTo=nil
    return false
end
function C:Return()
    local r=self:Trip()
    if not r or busy() or AetherGuideCharDB.activeGuideId~=r.destination or profile()~=r.profile then return false end
    if not E:GetGuide(r.id) then E:EnsureGuideLoaded(r.id) end
    local g=E:GetGuide(r.id)
    if not g or not g.steps[r.index] or E:StableStepIdentity(g.steps[r.index])~=r.identity
        or not E:IsStepApplicable(g.steps[r.index]) or path(g)~=r.branch or self:Trip()~=r then return false end
    local index,why,_,blocked=E.CampaignJourney:Entry(g,r.index)
    if not index and (why=="prerequisite" or why=="pickup") then index=blocked or r.index end
    -- Entry returns review when every remaining step has a personal
    -- receipt. Rejoin the original cursor and let normal completion run once.
    local finish=not index and why=="review" and E:IsQuestDone(g.steps[r.index].questId)
    if finish then index=r.index end
    if not index or not E:SelectGuide(g.id,index,false,r.anchor and r.anchor<r.index and r.anchor or nil) then return false end
    AetherGuideCharDB.adaptive.returnTo=nil
    E:FireEvent("CAMPAIGN_CLASS_RETURN",g,index,r)
    if finish then E:EvaluateProgress() end
    return true
end

function C:Open()
    if busy() then return end
    if not E:GetGuide(identify() or "") and E.LoadAdaptivePack then E:LoadAdaptivePack("AetherGuide_DungeonsAndClasses") end
    self.review=nil
    E.CampaignJourney:Open("classplan")
end
E.ActivityPages=E.ActivityPages or {}
E.ActivityPages.classplan=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local s,i,g=E:GetActiveStep()
    local list=C:Plan(g)
    local p=C.review
    if p and p.character==AetherGuideCharDB and p.source==g then
        row("Optional class trip  /  #"..p.quest)
        row(p.step.note or p.step.action)
        if p.risk then row(tostring(p.risk)) end
        row("Return  /  "..p.source.title.."  /  "..p.sourceIndex.."  /  "..p.profile)
        row("Start class trip",function()
            if p~=C.review or not C:Start(p) then E:Print(E.L["The class trip changed. Check your quest log and preview again."]) end
            C.review=nil
            open("journey")
        end)
        row("Cancel",function() C.review=nil;open("classplan") end)
    elseif not list then row("Select a campaign and check that the class pack is available.")
    elseif #list==0 then row("No outstanding class pickups found for this character.")
    else
        for _,entry in ipairs(list) do
            local x=entry
            row("#"..x.quest.."  /  "..(x.step.note or x.step.action))
            if x.source then row("Already in "..g.title.." at step "..x.source.." and "..x.guide.title..". One personal quest.")
            end
            if x.block then row(x.block.text)
            elseif not x.source or x.missed then row("Preview class trip",function()
                C.review=C:Preview(x.quest)
                if not C.review then E:Print(E.L["Resolve the current requirement or finish the active trip first."]) end
                open("classplan")
            end) end
        end
    end
    row("Back to Journey",function() C.review=nil;open("journey") end)
end
E:RegisterNoteLine("classMilestone",function(s,g)
    local trip=C:Trip()
    if not g or not (E.CampaignIntelligence:Managed(g) or (trip and g.id==trip.destination)) then return end
    if s and garments[s.questId] and C:Requirement(s) then return end
    return C:Tip(s)
end,17)
E:OnGameEvent("SPELLS_CHANGED","ClassProgression",function()
    if busy() then return end
    local s=E:GetActiveStep()
    if s and garments[s.questId] and s.action=="COMPLETE" then
        E:SetWaypoint(s)
        E.CampaignJourney:Refresh()
        if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    end
end)
