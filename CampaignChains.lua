-- Journey prerequisite review. Explorer records are advisory and requested
-- explicitly. Resolve one leg at a time, using only this character's receipts.
local E=AetherGuide
local A=E.CampaignAudit
local C={}
E.CampaignChains=C
local function busy()
    return not AetherGuideCharDB or E.saveBlocked or E.FoundationRecovery.closed or E.publishingStep
        or E.reviewGuide or E.CampaignJourney.pending or E:IsPaused() or E.ClassProgression:Trip()
        or E.JourneyState:IsOnHold() or (InCombatLockdown and InCombatLockdown())
end
-- A pickup's physical map can differ from the Explorer guide's home map.
-- Build once per registry revision outside combat. Store guide IDs and indices, never
-- full step objects. Release the index on a chapter change or logout.
local function index(side)
    if C.side==side and C.revision==E.registryRevision and C.lookup then return C.lookup end
    if InCombatLockdown and InCombatLockdown() then return end
    local lookup,ids={},{}
    for id,g in pairs(E:GetAllGuides()) do
        if g.pack=="explorer" and not g.imported and id:match("^complete_")
            and (g.faction==side or g.faction=="Both") then ids[#ids+1]=id end
    end
    table.sort(ids)
    for _,id in ipairs(ids) do
        for i,s in ipairs(E:GetGuide(id).steps) do
            if s.questId and s.action=="ACCEPT" then
                local t=lookup[s.questId] or {}
                t[#t+1]=id
                t[#t+1]=i
                lookup[s.questId]=t
            end
        end
    end
    C.lookup,C.side,C.revision=lookup,side,E.registryRevision
    return lookup
end
local function clear() C.lookup,C.chapter,C.revision,C.side=nil,nil,nil,nil end
E:RegisterCallback("STEP_CHANGED",function(g)
    if C.chapter and (not g or C.chapter~=g.id) then clear() end
end)
E:OnGameEvent("PLAYER_LOGOUT","CampaignChains",clear)
local function caution(s)
    return s.warn or ((s.elite or s.escort or s.dungeon or s.risk or s.timer or s.timed
        or s.protected or s.transport or s.indoor or s.floor or s.manualEntrance)
        and "Check the group, route and safety requirements in game.")
end
local function signature(s)
    return table.concat({E:StableStepIdentity(s),s.zoneMapId or 0,s.x or 0,s.y or 0,
        table.concat(s.pre or {},","),s.preNeed or 0,table.concat(s.excl or {},","),
        s.minLevel or 0,s.item or 0,tostring(caution(s)),tostring(s.gameWaypoint)},"/")
end
local function pickup(lookup,q)
    local found
    local candidates=lookup[q] or {}
    for j=1,#candidates,2 do
        local id,i=candidates[j],candidates[j+1]
        local g=E:GetGuide(id)
        local s=g and g.steps[i]
        if not s or s.questId~=q or s.action~="ACCEPT" then return nil,"Explorer changed. Reopen the guide." end
        if E:IsStepApplicable(s) then
            if E:IsStepSkipped(id,i) then return nil,"The pickup was skipped. Review that choice first." end
            if found and signature(found.s)~=signature(s) then return nil,"Multiple pickups differ. Review the source before travelling." end
            found=found or {g=g,i=i,s=s}
        end
    end
    if found then return found end
    return nil,"Check quest log. No eligible pickup in the loaded Explorer guides."
end
local function gamePoint(s)
    local f=C_QuestLog and C_QuestLog.GetNextWaypoint
    if not f or s.action=="ACCEPT" then return end
    local ok,m,x,y=pcall(f,s.questId)
    if not ok then return end
    m,x,y=E.Plain(m),E.Plain(x),E.Plain(y)
    if type(m)=="number" and m>0 and m%1==0 and type(x)=="number" and type(y)=="number"
        and x>=0 and x<=1 and y>=0 and y<=1 and (x>0 or y>0) then return m,x,y end
end
local function nextAction(ref,q,state)
    if state=="open" then return ref end
    local want=state=="ready" and "TURNIN" or "COMPLETE"
    for i,s in ipairs(ref.g.steps) do
        if s.questId==q and s.action==want and E:IsStepApplicable(s) then
            if E:IsStepSkipped(ref.g.id,i) then return end
            if want=="TURNIN" or not E.StepChecks.IsStepComplete(s,i,ref.g) then return {g=ref.g,i=i,s=s} end
        end
    end
end
local function unresolved(p,msg)
    p.message=msg
    return p
end
function C:Plan(g,i)
    local c=AetherGuideCharDB
    local p={g=g,i=i,c=c,prior=c and c.campaignRepair,chain={},warnings={}}
    if not c or not g or not i or not g.steps[i] or not E.CampaignJourney:Managed(g) then
        return unresolved(p,"Choose a campaign quest first.")
    end
    if c.campaignRepair and not c.campaignRepair.chainRoot then return unresolved(p,"Finish the current trip first.") end
    if A:Hidden() then return unresolved(p,"Missing leads are hidden by spoiler preferences.") end
    local root=g.steps[i]
    local b=E.CampaignIntelligence:Block(g,i)
    if not b then return unresolved(p,"No missing prerequisite. Resume your saved objective.") end
    if b.code~="unknown" and b.code~="handin" and b.code~="faction" then return unresolved(p,b.text) end
    local q=b.quest
    local _,_,side=E.StepChecks.PlayerIdentity()
    if not q or not side or side~=g.faction then return unresolved(p,"Verify faction and quest log.") end
    C.chapter=g.id
    local lookup=index(side)
    if not lookup then return unresolved(p,"Review the chain outside combat.") end
    local profile=E.LevelingProfiles:Current()
    local branch=E.Branches:PathKey(g)
    local anchor=c.guideProgress[g.id] or i
    local proof={g.id,i,anchor,branch,E:StableStepIdentity(root),profile.name,UnitLevel("player") or 0,
        E.JourneyState.revision,E.registryRevision or 0,b.code,b.quest}
    p.branch,p.anchor,p.profile=branch,anchor,profile.name
    local function manual(target,msg)
        p.q=target.s.questId
        p.target=target
        p.message=msg
        if not E.CampaignSources then return p end
        proof[#proof+1]=table.concat({"watch",target.g.id,target.i,signature(target.s),msg},":")
        p.watchKey=table.concat(proof,"|")
        return p
    end
    local exact=E.CampaignEvidence and E.CampaignEvidence:AtGiver(g,i)
    if exact then
        -- Keep the blocker visible. Suppress a stale trip while the player
        -- can inspect the actual offer, even when an earlier hand-in is disputed.
        p.chain[1]={q=root.questId,state="open",note=b.text}
        local t={questId=root.questId,action="ACCEPT",note=exact}
        return manual({g={id="campaign_source_"..root.questId,faction=side,steps={t}},i=1,s=t},exact)
    end
    if E.CampaignSources then
        local t,msg=E.CampaignSources:Verify(g,root,b,side)
        if t then
            p.chain[1]={q=root.questId,state="open",note=root.note}
            return manual(t,msg)
        end
    end
    if b.code=="faction" then return unresolved(p,b.text) end
    local seen={}
    for depth=1,16 do
        if seen[q] then return unresolved(p,"Circular prerequisites. Check quest log.") end
        seen[q]=true
        local state=A:Evidence(q)
        local node={q=q,state=state}
        p.chain[#p.chain+1]=node
        if state=="verify" or state=="done" then return unresolved(p,"Quest evidence changed. Check quest log.") end
        if state=="held" then
            local log=C_QuestLog or {}
            local ok,ready=pcall(log.ReadyForTurnIn or log.IsComplete,q)
            if not ok or E.Plain(ready)~=false then return unresolved(p,"Check quest log for the objective state.") end
        end
        if state=="failed" then return unresolved(p,"Review the failed quest and its restart conditions.") end
        if q==95601 and state=="open" and E.CampaignSources then
            local lead,text=E.CampaignSources:RiverLead(g,side)
            if lead then
                p.chain[#p.chain+1]={q=95417,state=A:Evidence(95417),note=text}
                return manual(lead,text)
            end
        end
        if state=="open" and A:Conflict(q,side) then
            return unresolved(p,"Faction references disagree or point to the other faction. Verify with the current giver.")
        end
        local localIndex=E.StepChecks.FirstAccept(g,q)
        if localIndex and E:IsStepSkipped(g.id,localIndex) then return unresolved(p,"Review the skipped pickup in your chapter.") end
        local src,why=pickup(lookup,q)
        if not src and not lookup[q] and E.CampaignSources then src=E.CampaignSources:Lookup(q,side) end
        if not src then return unresolved(p,why) end
        local s=src.s
        node.note=s.note
        node.map=s.zoneMapId
        proof[#proof+1]=table.concat({q,state,src.g.id,src.i,signature(s)},":")
        local hazard=caution(s)
        if hazard then p.warnings[#p.warnings+1]="#"..q.."  /  "..tostring(hazard) end
        local missing={}
        if state=="open" then
            for _,other in ipairs(s.excl or {}) do
                if A:Evidence(other)~="open" then return unresolved(p,"Check the alternative quest #"..other.." before proceeding.") end
            end
            local have,unique=0,{}
            for _,id in ipairs(s.pre or {}) do
                if not unique[id] then
                    unique[id]=true
                    local status=A:Evidence(id)
                    proof[#proof+1]=id.."="..status
                    if status=="done" then have=have+1 else missing[#missing+1]=id end
                end
            end
            local need=(s.preNeed or #(s.pre or {}))-have
            if need>#missing then return unresolved(p,"Invalid requirement. Check quest log.") end
            if need>0 and need<#missing then
                return unresolved(p,("Choose %d hand-in(s) from %s. No path selected."):format(need,table.concat(missing,", ")))
            end
            if need<=0 then missing={} end
        end
        if #missing>0 then
            node.missing=missing
            q=missing[1]
        else
            local target=nextAction(src,q,state)
            if not target then return unresolved(p,"Check quest log for the remaining objective or hand-in.") end
            local t=target.s
            p.target=target
            p.q=q
            if t~=s and caution(t) then p.warnings[#p.warnings+1]=tostring(caution(t)) end
            local block=E.CampaignIntelligence:Block(target.g,target.i)
            if block then return unresolved(p,block.text) end
            local item=E.ItemStarts and E.ItemStarts:Source(t)
            if item and item.inBags then return unresolved(p,item.hint) end
            if #p.warnings>0 or E:IsHardcoreProfile() or not profile.optional then
                return manual(target,"Check safety and group requirements. Only the quest log can confirm this step.")
            end
            local map,x,y
            if t.gameWaypoint then
                map,x,y=gamePoint(t)
                if not map then return manual(target,"Check quest log. Waiting for a valid game waypoint.") end
            else map,x,y=E:GetStepPoint(t) end
            if not map then return manual(target,"No confirmed location. Check quest log.") end
            p.map,p.x,p.y=map,x,y
            proof[#proof+1]=table.concat({target.i,signature(t),map,x,y},":")
            p.key=table.concat(proof,"|")
            p.branch,p.anchor,p.profile=branch,anchor,profile.name
            return p
        end
    end
    return unresolved(p,"Review the rest of this long chain manually.")
end

local function commit(self,p,field)
    if not p or not p[field] or busy() or AetherGuideCharDB~=p.c or p.prior~=p.c.campaignRepair then return false end
    local s,i,g=E:GetActiveStep()
    if g~=p.g or i~=p.i or s~=g.steps[i] then return false end
    if p.prior and (not p.prior.chainRoot or not E.CampaignRecovery:Matches(p.prior,g,i)) then return false end
    local now=self:Plan(g,i)
    if now[field]~=p[field] then return false end
    local t=now.target
    if p.prior then E:FireEvent("CAMPAIGN_TRIP","leg") end
    p.c.campaignRepair={guide=g.id,step=i,anchor=now.anchor,branch=now.branch,profile=now.profile,
        identity=E:StableStepIdentity(s),chainRoot=now.chain[1].q,zoneGuide=t.g.id,zoneMap=now.map,
        index=t.i,action=t.s.action,quest=now.q,targetIdentity=E:StableStepIdentity(t.s),
        watch=field=="watchKey" or nil,map=now.map,x=now.x,y=now.y,text=t.s.note or t.s.action}
    E.CampaignRecovery:RefreshTarget()
    return true
end
function C:Start(p) return commit(self,p,"key") end
function C:Watch(p) return commit(self,p,"watchKey") end
function C:State(r,g,i)
    if A:Hidden() then return "review","Hidden lead. Resume or review spoiler preferences." end
    local state=A:Evidence(r.quest)
    if state=="done" or (r.action=="ACCEPT" and (state=="held" or state=="ready"))
        or (r.action=="COMPLETE" and state=="ready") then
        return "done","Step confirmed. Review the next requirement or resume leveling."
    end
    local source=E.CampaignSources and E.CampaignSources:Known(r.zoneGuide,r.quest,g.faction)
    if not source and not E:GetGuide(r.zoneGuide) then return "review","Reload Explorer or return to your campaign." end
    local p=self:Plan(g,i)
    local t=p.target
    if not t or t.g.id~=r.zoneGuide or t.i~=r.index or p.q~=r.quest or p.chain[1].q~=r.chainRoot
        or t.s.action~=r.action or E:StableStepIdentity(t.s)~=r.targetIdentity then
        return "review",p.message or "Requirements changed. Review the chain before continuing."
    end
    if r.watch then
        if p.key then return "review","A location is available. Review it before tracking." end
        if p.watchKey then return "watch",t.s.note or p.message end
        return "review",p.message or "Check the current quest log."
    end
    if not p.key or p.map~=r.map or math.abs(p.x-r.x)>0.00001 or math.abs(p.y-r.y)>0.00001 then
        return "review",p.message or "Requirements changed. Review the chain before continuing."
    end
    return "active",t.s.note or t.s.action
end
function C:Open()
    if busy() then return end
    local s,i,g=E:GetActiveStep()
    local r=AetherGuideCharDB.campaignRepair
    if r and (not r.chainRoot or not E.CampaignRecovery:Matches(r,g,i)) then return E.CampaignJourney:Open() end
    if not s or not s.questId or s~=g.steps[i] or not E.CampaignJourney:Managed(g) then
        E:Print(E.L["Choose a campaign quest first."])
        return
    end
    local b=E.CampaignIntelligence:Block(g,i)
    if b and (b.code=="unknown" or b.code=="handin") and not A:Hidden() and E.LoadAdaptivePack then
        E:LoadAdaptivePack("AetherGuide_Explorer")
    end
    E.CampaignJourney:Open("chain")
end
E.ActivityPages.chain=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    if busy() then row("Review requirements outside combat.");return end
    local s,i,g=E:GetActiveStep()
    if not s or not g or not E.CampaignJourney:Managed(g) then row("Reopen the current campaign.");return end
    local p=C:Plan(g,i)
    row(g.title.."  /  Saved step "..i)
    local note,state
    if E.CampaignEvidence then note,state=E.CampaignEvidence:PickupCheck(g,i) end
    if note then row(note) end
    if not note or state=="earlier" or state=="check" then
        local hint=E.CampaignSources and E.CampaignSources:Hint(g,s)
        if hint then row(hint) end
    end
    for n=#p.chain,1,-1 do
        local v=p.chain[n]
        row("#"..v.q.."  /  "..v.state..(v.map and ("  /  Map "..v.map) or ""))
        if v.note then row(v.note) end
        if v.missing and #v.missing>1 then row("Hand-ins still needed  /  "..table.concat(v.missing,", ")) end
    end
    for _,w in ipairs(p.warnings) do row("Warning  /  "..w) end
    if p.target and p.target.s.action~="ACCEPT" then row(p.target.s.note or p.target.s.action) end
    if p.message then row(p.message) end
    if p.watchKey then
        row("Watch quest log without a waypoint  /  Keep step "..i,function()
            if not C:Watch(p) then E:Print(E.L["Review the updated quest conditions first."]) end
            open("journey")
        end)
    end
    if p.key then
        row(("Next stop  /  Map %d  /  %.1f, %.1f"):format(p.map,p.x*100,p.y*100))
        if p.map~=s.zoneMapId then row("Cross-zone trip. Review the travel and return before leaving.") end
        row("Track this leg and keep step "..i,function()
            if not C:Start(p) then E:Print(E.L["The route or quest log changed. Review again."]) end
            open("journey")
        end)
    end
    row("Refresh chain",function() C:Open() end)
    row("Back to Journey",function() open("journey") end)
end
