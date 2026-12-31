-- Recovery changes only the immediate navigation target. The selected
-- chapter, branch, personal log, checkpoint and campaign anchor stay intact.
local E=AetherGuide
local Q={}
E.CampaignRecovery=Q
local function safe(fn,q)
    if type(fn)~="function" then return end
    local ok,v=pcall(fn,q)
    if ok and type(E.Plain(v))=="boolean" then return E.Plain(v) end
end
local function held(q) return safe(C_QuestLog and C_QuestLog.IsOnQuest,q) end
local function busy()
    return not AetherGuideCharDB or E.saveBlocked or E.FoundationRecovery.closed or E.publishingStep
        or E.reviewGuide or E.CampaignJourney.pending or E:IsPaused() or E.ClassProgression:Trip()
        or (InCombatLockdown and InCombatLockdown())
end
local function path(g) return E.Branches:PathKey(g) end
function Q:Failure(q)
    if not q then return end
    local failed=safe(C_QuestLog and C_QuestLog.IsFailed,q)
    if failed==nil and E.QuestFailure and E.QuestFailure.told then failed=E.QuestFailure.told[q] end
    if not failed or held(q)~=true or E:IsQuestDone(q) then return end
    local kind=E.QuestFailure and E.QuestFailure:Kind(q)
    local text=kind=="escort" and "Escort failed. Check the log, let the escort reset and regroup before restarting."
        or kind=="timed" and "Timed quest failed. Prepare the route before restarting the timer."
        or "Quest failed. Check the log and restart with the quest giver."
    return {code="failed",quest=q,text=text.." Abandon only if the game requires it."}
end
local function reference(g,i,q,out)
    local qi=E.QuestIntel
    if not qi or not qi:Ready(false) then return end
    local ref=qi.Ref and qi.Ref(q)
    if ref then
        local side=UnitFactionGroup and UnitFactionGroup("player")
        if ref.side and (not side or ref.side~=side:sub(1,1)) then return end
        if ref.level and (not UnitLevel or (UnitLevel("player") or 0)<ref.level) then return end
        for _,v in ipairs(ref.pre or {}) do if not E:IsQuestDone(v) then return end end
    end
    local here=C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local map=here or g.steps[i].zoneMapId
    for _,v in ipairs(qi:Givers(q,map)) do
        if v.map and v.x and v.y and v.x>=0 and v.x<=100 and v.y>=0 and v.y<=100 then
            out[#out+1]={q=q,mode="ACCEPT",npc=v.npc,map=v.map,x=v.x/100,y=v.y/100,
                text=v.name.."  /  Reference pickup. Verify availability with the NPC."}
        end
    end
end
local function target(g,n,mode,out)
    local s=g.steps[n]
    if not s or not E:IsStepApplicable(s) or E:IsStepSkipped(g.id,n) then return end
    local map,x,y=E:GetStepPoint(s)
    local giver=E.ItemStarts and E.ItemStarts:Source(s)
    if giver and giver.inBags then map,x,y=nil,nil,nil end
    local r={q=s.questId,mode=mode,index=n,map=map,x=x,y=y,
        text=giver and giver.hint or s.note or s.action,warning=s.warn,identity=E:StableStepIdentity(s)}
    if s.class and E.ClassProgression:Requirement(s) then return end
    if s.risk or s.escort or s.timed or s.elite or s.dungeon or s.protected then
        r.warning=r.warning or "Check risk and the ordered steps before following this objective."
    end
    out[#out+1]=r
end
local function firstTask(g,q,found)
    if E:IsQuestDone(q) or held(q)==nil then return end
    local want=held(q) and "COMPLETE" or "ACCEPT"
    if held(q) then
        local ready=safe(C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete,q)
        if ready==nil or Q:Failure(q) then return end
        if ready then want="TURNIN" end
    end
    for n,s in ipairs(g.steps) do
        if s.questId==q and s.action==want and E:IsStepApplicable(s) then
            if E:IsStepSkipped(g.id,n) then return end
            if want~="COMPLETE" or not E.StepChecks.IsStepComplete(s,n,g) then
                local issue=E.CampaignIntelligence:Block(g,n)
                if not issue then target(g,n,want,found) end
                return
            end
        end
    end
end
local function goalKey(v)
    return table.concat({v.q,v.mode,v.index or 0,v.npc or 0,v.map or 0,v.x or 0,v.y or 0,
        v.identity or "",tostring(v.warning or "")},"/")
end
function Q:Inspect()
    local c=AetherGuideCharDB
    local s,i,g=E:GetActiveStep()
    if not s or not E.CampaignJourney:Managed(g) or s~=g.steps[i] or not c then return end
    local b=E.CampaignIntelligence:Block(g,i)
    local p={c=c,g=g,i=i,s=s,b=b,targets={},nextQuests={},prereqs={}}
    local q=s.questId
    if q then
        local accept=E.StepChecks.FirstAccept(g,q)
        local source=accept and g.steps[accept] or s
        p.source=accept
        if E.ItemStarts then p.giver=E.ItemStarts:Source(source) end
        for _,v in ipairs(source.pre or {}) do
            local state=E:IsQuestDone(v) and "Handed in" or held(v) and "In log" or held(v)==false and "Missing" or "Check log"
            p.prereqs[#p.prereqs+1]="#"..v.."  /  "..state
        end
        p.need=source.preNeed or #p.prereqs
        local seen={}
        for _,v in ipairs(g.steps) do
            if v.action=="ACCEPT" and v.pre and E:IsStepApplicable(v) and not seen[v.questId] and not E:IsQuestDone(v.questId) then
                for _,id in ipairs(v.pre) do
                    if id==q then
                        p.nextQuests[#p.nextQuests+1]=v.questId
                        seen[v.questId]=true
                        break
                    end
                end
            end
        end
    end
    if not b then return p end
    if b.code=="choice" then
        for _,v in ipairs(b.options or {}) do firstTask(g,v,p.targets) end
    elseif b.code=="pickup" or b.code=="handin" or b.code=="unfinished" then
        firstTask(g,b.quest,p.targets)
    elseif b.code=="unknown" and held(b.quest)==false then
        reference(g,i,b.quest,p.targets)
    end
    local proof={g.id,i,E.JourneyState.revision,E:StableStepIdentity(s),path(g),
        c.guideProgress[g.id] or i,E.LevelingProfiles:Current().name,tostring(E:IsHardcoreProfile()),
        b.code,b.quest or 0,b.text,table.concat(p.prereqs,"/")}
    for _,v in ipairs(p.targets) do
        v.key=goalKey(v)
        proof[#proof+1]=v.key
    end
    p.signature=table.concat(proof,"|")
    return p
end
local function refresh()
    E:ClearOwnedWaypoint()
    E:SetWaypoint((E:GetActiveStep()))
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    if E.RedrawTracker then E.RedrawTracker() end
    E.CampaignJourney:Refresh()
end
function Q:RefreshTarget()
    E:FireEvent("CAMPAIGN_TRIP","detour")
    refresh()
end
function Q:Start(p,k)
    if busy() or not p or p.c~=AetherGuideCharDB or p.c.campaignRepair then return false end
    local current=self:Inspect()
    if not current or not current.b or current.g~=p.g or p.signature~=current.signature then return false end
    local v=current.targets[k]
    if not v or (E:IsHardcoreProfile() and (v.npc or v.warning)) then return false end
    local c,g=current.c,current.g
    c.campaignRepair={guide=g.id,step=current.i,anchor=c.guideProgress[g.id] or current.i,
        identity=E:StableStepIdentity(current.s),branch=path(g),profile=E.LevelingProfiles:Current().name,
        quest=v.q,action=v.mode,index=v.index,targetIdentity=v.identity,npc=v.npc,
        map=v.map,x=v.x,y=v.y,text=v.text,warning=v.warning and tostring(v.warning) or nil}
    self:RefreshTarget()
    return true
end
function Q:Matches(r,g,i)
    if not r or not g or r.guide~=g.id or i~=r.step or not g.steps[i]
        or not E:IsStepApplicable(g.steps[i]) or E:IsStepSkipped(g.id,i)
        or r.branch~=path(g) or E.LevelingProfiles:Current().name~=r.profile
        or E:StableStepIdentity(g.steps[i])~=r.identity
        or (AetherGuideCharDB.guideProgress[g.id] or i)~=r.anchor then return false end
    if r.index and not r.zoneGuide then
        local t=g.steps[r.index]
        if not t or t.questId~=r.quest or t.action~=r.action or not E:IsStepApplicable(t)
            or E:IsStepSkipped(g.id,r.index) or E:StableStepIdentity(t)~=r.targetIdentity then return false end
    end
    return true
end
function Q:State(r,g,i)
    if not self:Matches(r,g,i) then return "changed","The chapter or branch changed. Review the saved step before resuming." end
    if r.chainRoot and E.CampaignChains then return E.CampaignChains:State(r,g,i) end
    if r.zoneGuide then
        if E.CampaignZones then return E.CampaignZones:State(r,g,i) end
        return "review","Zone data unavailable. Return to the campaign."
    end
    local q=r.quest
    if E:IsQuestDone(q) or E:IsQuestDone(g.steps[i].questId) then return "done","Hand-in confirmed. Resume leveling." end
    local has=held(q)
    if has==nil then return "log","Check quest log before continuing." end
    local failure=self:Failure(q)
    if failure then return "failed",failure.text end
    if r.action=="ACCEPT" and has then return "done","Pickup confirmed. Resume leveling to check the next requirement." end
    if r.action~="ACCEPT" and not has then return "lost","Quest no longer in log. Resume and review its pickup." end
    if r.action=="COMPLETE" and E.StepChecks.IsStepComplete(g.steps[r.index],r.index,g) then
        return "done","Objective confirmed. Resume leveling to check the hand-in."
    end
    local issue=E.CampaignIntelligence:Block(g,i)
    if issue and issue.code=="choice" then
        local eligible=false
        for _,v in ipairs(issue.options or {}) do if v==q then eligible=true end end
        if not eligible then return "review","The chosen requirement changed. Review before continuing." end
    end
    if not issue or (issue.code~="choice" and issue.quest~=q) then
        return "review","Requirements changed. Resume to check the next objective."
    end
    return "active",r.text
end
function Q:Point(s)
    local c=AetherGuideCharDB
    local r=c and c.campaignRepair
    if not r then return false end
    local g=E:GetActiveGuide()
    if not g or g.steps[c.stepIndex]~=s then return false end
    if self:State(r,g,c.stepIndex)~="active" then return true end
    return true,r.map,r.x,r.y
end
function Q:Return(r)
    if busy() or not r or r~=AetherGuideCharDB.campaignRepair then return false end
    local _,i,g=E:GetActiveStep()
    if not self:Matches(r,g,i) then return false end
    E:FireEvent("CAMPAIGN_TRIP","rejoin")
    AetherGuideCharDB.campaignRepair=nil
    local rev=E.JourneyState.revision
    E:EvaluateProgress()
    if rev==E.JourneyState.revision then refresh() end
    return true
end
function Q:Rows(row,open)
    local c=AetherGuideCharDB
    local r=c.campaignRepair
    if not r then return end
    local g=E:GetActiveGuide()
    local state,text=self:State(r,g,c.stepIndex)
    row(r.watch and "Watching quest log  /  No waypoint" or r.chainRoot and "Quest chain" or r.zoneGuide and "Optional zone objective" or ("Quest recovery  /  #"..r.quest))
    if r.chainRoot and state~="changed" and E.CampaignChains then
        row("Review next requirement",function() E.CampaignChains:Open() end)
    end
    if r.zoneGuide and state=="review" and E.LoadAdaptivePack and not E:GetGuide(r.zoneGuide)
        and (not r.zoneGuide:match("^campaign_source_") or not E.CampaignChains.lookup) then
        row("Reload zone data",function()
            if not busy() and c==AetherGuideCharDB and c.campaignRepair==r then
                E:LoadAdaptivePack("AetherGuide_Explorer")
                refresh();open("journey")
            end
        end)
    end
    row(text)
    if r.warning then row("Warning  /  "..r.warning) end
    row("Rejoin  /  "..r.guide.."  /  "..r.step.."  /  "..r.profile)
    if state=="changed" then
        row("Dismiss old target and keep current progress",function()
            if not busy() and c==AetherGuideCharDB and c.campaignRepair==r then
                c.campaignRepair=nil;refresh();open("journey")
            end
        end)
    else
        row("Resume leveling",function()
            if not self:Return(r) then E:Print(E.L["Check your saved objective outside combat."]) end
            open("journey")
        end)
    end
    return true
end
function Q:Open()
    if busy() then return end
    if AetherGuideCharDB.campaignRepair then return E.CampaignJourney:Open() end
    local _,i,g=E:GetActiveStep()
    local b=g and E.CampaignIntelligence:Block(g,i)
    if b and b.code=="unknown" and E.QuestIntel then E.QuestIntel:Ready(true) end
    E.CampaignJourney:Open("repair")
end
E.ActivityPages.repair=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local p=Q:Inspect()
    if p then
        row("Current  /  "..(p.s.note or p.s.action))
        if p.s.warn then row("Warning  /  "..p.s.warn) end
        if p.b then row(p.b.text) end
        if p.b and E.CampaignChains and (p.b.code=="unknown" or p.b.code=="handin" or p.b.code=="faction") then
            row("Trace missing chain",function() E.CampaignChains:Open() end)
        end
        if p.source then row("Pickup  /  "..(p.g.steps[p.source].note or ("Step "..p.source))) end
        if p.giver then row(p.giver.hint or p.giver.label) end
        if #p.prereqs>0 then
            row("Hand-ins required  /  "..p.need.." of "..#p.prereqs)
            for _,v in ipairs(p.prereqs) do row(v) end
        end
        if #p.nextQuests>0 then row("Follow-up pickups  /  "..table.concat(p.nextQuests,", ")) end
        if p.b and p.b.code=="unknown" and E.CampaignZones and not E.CampaignAudit:Hidden() then
            row("Look for this pickup in other zones",function() E.CampaignZones:Locate(p.g,p.i,p.b.quest) end)
        end
        if p.b and p.b.code=="unknown" and #p.targets==0 then
            row(E.QuestIntel and E.QuestIntel.indexing and "Looking up possible givers. Refresh to check again." or
                "No confirmed pickup here. Check the quest log and the NPC before travelling.")
        end
        for k,v in ipairs(p.targets) do
            local pick=k
            row("#"..v.q.."  /  "..v.text)
            if v.map then row(("Map %s  /  %.1f, %.1f"):format(v.map,v.x*100,v.y*100)) end
            if v.warning then row("Warning  /  "..tostring(v.warning)) end
            if E:IsHardcoreProfile() and (v.warning or v.npc) then row("Hardcore  /  Verify this step manually.")
            else
                row("Track and return to step "..p.i,function()
                    if not Q:Start(p,pick) then E:Print(E.L["Requirements changed. Review again outside combat."]) end
                    open("journey")
                end)
            end
        end
    end
    row("Refresh requirements",function() Q:Open() end)
    row("Back to Journey",function() open("journey") end)
end
E:RegisterNoteLine("repairTarget",function(s,g,i)
    local r=AetherGuideCharDB and AetherGuideCharDB.campaignRepair
    if not r or not g then return end
    local _,text=Q:State(r,g,i)
    if r.chainRoot then return "Quest chain  /  "..text end
    if r.zoneGuide then return "Zone  /  "..text end
    return "Recovery #"..r.quest.."  /  "..text
end,4)
E:OnGameEvent("QUEST_LOG_UPDATE","CampaignRecovery",function()
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair and not busy() then
        E:SetWaypoint((E:GetActiveStep()))
    end
end)
