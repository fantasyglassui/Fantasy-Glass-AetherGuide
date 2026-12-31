-- Campaign 10. Givers are review references from the bundled ATT snapshot.
-- A conflicting source or missing prerequisite never changes the route.
local E=AetherGuide
local F=E.CampaignField
local W={}
E.CampaignEvidence=W
local targets={
    [873]={title="Isha Awak",npc=3388,map=1413,giver="Mahren Skyseer",refs={874}},
    [874]={title="Mahren Skyseer",npc=3387,map=1413,giver="Jorn Skyseer",refs={913}},
    [90647]={title="The Staff of the Mountain",npc=256222,map=2482,giver="Ketharas",refs={92317,92335,92500}},
    [90865]={title="Eyes of the Watchers",npc=264089,map=2482,giver="Eluneth",refs={}},
    [92169]={title="Paying Back the Pact",npc=40833,map=2482,giver="Tiala Whitemane",refs={90647}},
    [92551]={title="Stolen Supplies",npc=252172,map=2521,giver="Danarii Bellowveil",refs={}},
    [92833]={title="Ve'han's Fall",npc=40833,map=2482,giver="Tiala Whitemane",refs={92169}},
    [93606]={title="Not on Squealing Terms",npc=253527,map=2652,giver="Kog'thug the Brave",refs={93604}},
    [93848]={title="Work Well Done",npc=40833,map=2482,giver="Tiala Whitemane",refs={92833}},
    [94972]={title="Tome of Twilight",npc=256710,map=2548,giver="Tran'gul",refs={95278,94672,94680,94727,94744,94745,94748,94768,95417,95418,95420,95424,95425,95427,95428,95431,95432,95601,95602}},
    [95183]={title="Step One: Rock",npc=263440,map=2548,giver="Hamur",refs={95424}},
    [95417]={title="The Purple Ones",npc=260931,map=2548,giver="Clubtoe",refs={95424}},
    [95424]={title="Might Makes Right",npc=255829,map=2548,giver="Clugfist",refs={95420}},
    [95425]={title="Unworthy Champion",npc=255829,map=2548,giver="Clugfist",refs={95420}},
    [95793]={title="Stemming the Demon Tide",npc=249052,map=2482,giver="Witherbeard",refs={}},
    [96833]={title="Venom Maws",npc=266803,map=2482,giver="Quintus Wainworth",refs={}},
    [97332]={title="Twice Misplaced Trust",npc=4631,map=1434,giver="Wharfmaster Lozgil",refs={97328,97331}},
    [99670]={title="Return to Jereman",npc=40833,map=2482,giver="Tiala Whitemane",refs={92833}},
}
W.targets=targets
local function read(fn,...)
    if type(fn)~="function" then return end
    local ok,value=pcall(fn,...)
    if ok then return E.Plain(value) end
end
local function npc()
    local guid=read(UnitGUID,"npc")
    if type(guid)~="string" then return end
    local id=tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
    if id and id>0 and id<100000000 then return id end
end
-- Some clients expose questId instead of questID. Reject a contradictory
-- pair and never infer an offer from the localized title or list position.
local function matches(row,q)
    if type(row)~="table" then return false end
    local a,b=E.Plain(row.questID),E.Plain(row.questId)
    if a~=nil and b~=nil and a~=b then return false end
    return (a or b)==q
end
function W:Offered(q)
    if not targets[q] then return false end
    local list=read(C_GossipInfo and C_GossipInfo.GetAvailableQuests)
    if type(list)=="table" then
        for _,row in ipairs(list) do
            if matches(row,q) then return true end
        end
    end
    return false
end
-- Only build the small reverse index for the shipped review steps.
-- A prerequisite may be completed long before its dependent is visited.
local earlier={Alliance={},Horde={}}
for guide,steps in pairs(F and F.cases or {}) do
    local set=earlier[guide:find("_horde_",1,true) and "Horde" or "Alliance"]
    for _,id in pairs(steps) do
        for _,ref in ipairs(targets[id] and targets[id].refs or {}) do set[ref]=true end
    end
end
function W:Earlier(side,id)
    return earlier[side] and earlier[side][id] or false
end
-- The guide's location and giver ID must both agree with the live window.
-- A correct offer never changes eligibility, a receipt or the saved cursor.
local detail
local function clearDetail() detail=nil end
function W:Exact(q)
    local t=targets[q]
    if not t or npc()~=t.npc or read(C_Map and C_Map.GetBestMapForUnit,"player")~=t.map then return false end
    return (detail==q and read(GetQuestID)==q) or self:Offered(q)
end
function W:AtGiver(g,i)
    local s=g and g.steps and g.steps[i]
    local q=s and s.questId
    local t=targets[q]
    if not t or not F.cases[g.id] or F.cases[g.id][i]~=q or g.imported or s.action~="ACCEPT"
        or s.zoneMapId~=t.map or E.CampaignAudit:Hidden() or E:IsStepSkipped(g.id,i)
        or not E:IsStepApplicable(s) or not self:Exact(q) then return end
    local active,n,current=E:GetActiveStep()
    local _,_,side=E.StepChecks.PlayerIdentity()
    if active~=s or current~=g or i~=n or side~=g.faction or E.reviewGuide or E:IsPaused()
        or E.saveBlocked or E.JourneyState:IsOnHold() or E.CampaignAudit:Evidence(q)~="open"
        or (s.minLevel and (read(UnitLevel,"player") or 0)<s.minLevel) then return end
    return t.giver.." offers #"..q.." here. Check the requirements in game. Only your quest log confirms pickup."
end
E:OnGameEvent("QUEST_FINISHED","CampaignEvidence",clearDetail)
E:OnGameEvent("GOSSIP_CLOSED","CampaignEvidence",clearDetail)
E:OnGameEvent("PLAYER_LEAVING_WORLD","CampaignEvidence",clearDetail)
-- On-demand chain review works with recording off. A route prerequisite
-- is an authored lead. Only personal evidence can confirm a hand-in.
function W:PickupCheck(g,i)
    local q=g and F.cases[g.id] and F.cases[g.id][i]
    local t=targets[q]
    local s=t and g.steps and g.steps[i]
    if not s or g.imported or s.action~="ACCEPT" or s.questId~=q or s.zoneMapId~=t.map
        or E.saveBlocked or E.reviewGuide or E.CampaignAudit:Hidden()
        or (InCombatLockdown and InCombatLockdown()) or E:IsStepSkipped(g.id,i)
        or not E:IsStepApplicable(s) then return end
    local _,_,side=E.StepChecks.PlayerIdentity()
    if g.faction~=side or (side~="Alliance" and side~="Horde") then return end
    local state=E.CampaignAudit:Evidence(q)
    local label=t.title.." #"..q.."  /  "
    if state=="done" then return label.."Hand-in confirmed for this character.",state end
    if state=="ready" then return label.."Ready to turn in. Check the destination in your log.",state end
    if state=="held" then return label.."In your log. Continue the current objective.",state end
    if state=="failed" then return label.."Failed. Review recovery before retrying.",state end
    if state~="open" then return label.."Quest log unavailable. Verify before leaving.",state end
    local offer=self:AtGiver(g,i)
    if offer then return offer,"offer" end
    local count,first=0
    for _,id in ipairs(t.refs) do
        if E.CampaignAudit:Evidence(id)=="done" then count=count+1
        elseif not first then first=id end
    end
    if first then
        return label..count.."/"..#t.refs.." earlier hand-ins confirmed. Check #"..first.." next.","earlier"
    end
    return label.."Check the exact pickup with "..t.giver..". Availability is unconfirmed.","check"
end
local function lookup(r,g,q)
    local v=r and r.evidence[q]
    if g and type(v)=="table" and v.guide==g.id and type(v.refs)=="table"
        and type(v.sources)=="table" and F.cases[g.id] and F.cases[g.id][v.step]==q
        and not r.handed[q] and v.path==E.Branches:PathKey(g) then return v end
end
-- A pickup can survive a normal break. An unaccepted offer cannot be
-- carried forward from an earlier session or a prerequisite trip.
function W:Boundary(r,kind,id,state,map)
    if not r.check then return end
    local q=F.cases[r.guide] and F.cases[r.guide][r.step]
    local v=q and r.evidence[q]
    if type(v)~="table" or v.picked or not targets[q] then return end
    local changed=kind=="reload" or kind=="logout" or kind=="class" and state=="depart"
        or kind=="zone" and map~=targets[q].map
        or kind=="detour" and id~=q
        or kind=="quest" and state=="done" and type(v.refs)=="table" and v.refs[id]~=nil
    if changed then
        self:Cancel(q)
        if v.match then v.stale=true end
        v.match,v.meeting,v.sources=nil,nil,{}
    end
end
local function basis(r,g,q,v)
    for _,id in ipairs(targets[q].refs) do
        local state=E.CampaignAudit:Evidence(id)
        if state=="done" then state=r.states[id]=="done" and "handed" or "flagged" end
        if state~=v.refs[id] and F:EvidenceRow(r,g,v.step,id,"basis",state) then v.refs[id]=state end
    end
end
function W:Visit(r,g,i,q)
    if not targets[q] or r.handed[q] then return end
    self:Cancel(q)
    local v={guide=g.id,step=i,refs={},sources={},path=E.Branches:PathKey(g)}
    r.evidence[q]=v
    basis(r,g,q,v)
end
function W:Pickup(r,g,q,state)
    if not targets[q] or not r or F:Active()~=r or E.reviewGuide or E:IsPaused() or E.JourneyState:IsOnHold() then return end
    local v=lookup(r,g,q)
    if not v or v.picked or v.reported then return end
    basis(r,g,q,v)
    if F:EvidenceRow(r,g,v.step,q,"pickup",state or "accepted") then
        v.picked=true
        v.unlinked=not v.match
    end
end
-- An acceptance may be delivered one log refresh before IsOnQuest.
-- Keep only the event and its original visit in memory. Never infer a
-- pickup from a log refresh, a prior completion, or a fresh attempt.
local pending={}
function W:Cancel(q)
    if q then pending[q]=nil else pending={} end
end
local function eligible(r,g,q)
    if not r or not g or g.imported or E.reviewGuide or E:IsPaused() or E.JourneyState:IsOnHold()
        or r.exited or r.away or r.guide~=g.id or not r.visited[q] then return end
    local v=lookup(r,g,q)
    if v and not v.picked and not v.reported and r.step==v.step then return v end
end
function W:Accepted(q)
    if detail==q then clearDetail() end
    F:Reopened(q,false)
    local r,g=F:Active(),E:GetActiveGuide()
    local v=eligible(r,g,q)
    if not v then return end
    if read(C_QuestLog and C_QuestLog.IsOnQuest,q)==true then
        pending[q]=nil
        self:Pickup(r,g,q)
    elseif not pending[q] then
        local now=read(GetTime)
        if type(now)=="number" then pending[q]={log=r,visit=v,time=now} end
    end
end
function W:Reconcile()
    if not next(pending) then return end
    local r,g,now=F:Active(),E:GetActiveGuide(),read(GetTime)
    for q,p in pairs(pending) do
        if p.log~=r or p.visit~=eligible(r,g,q) or type(now)~="number"
            or not (now>=p.time and now-p.time<=3) then
            pending[q]=nil
        elseif read(C_QuestLog and C_QuestLog.IsOnQuest,q)==true then
            pending[q]=nil
            self:Pickup(r,g,q,"accepted_late")
        end
    end
end
E:OnGameEvent("PLAYER_LOGOUT","CampaignEvidence",function() W:Cancel();clearDetail() end)
local function inspect(mode,liveList)
    local r=F:Active()
    if not r or not r.check or E.reviewGuide or E:IsPaused() or E.JourneyState:IsOnHold() then return end
    local s,i,g=E:GetActiveStep()
    local q=s and s.questId
    if not targets[q] or not g or g.imported or s~=g.steps[i] then return end
    local v=lookup(r,g,q)
    if not v or v.step~=i then return end
    local id=npc()
    if not id then return end
    if mode=="detail" then
        if read(GetQuestID)~=q then return end
    else
        local list=read(C_GossipInfo and C_GossipInfo.GetAvailableQuests)
        if type(list)~="table" then return end
        local found=false
        for _,entry in ipairs(list) do
            if matches(entry,q) then found=true;break end
        end
        if not found then
            -- A gossip snapshot can explain a missing offer. It can never
            -- prove ineligibility, suppress a detail event or grant credit.
            if liveList and not v.picked and not v.meeting and id==targets[q].npc
                and read(C_Map and C_Map.GetBestMapForUnit,"player")==targets[q].map
                and E.CampaignAudit:Evidence(q)=="open" then
                basis(r,g,q,v)
                if F:EvidenceRow(r,g,i,q,"meeting","unlisted."..id) then v.meeting=true end
            end
            return
        end
    end
    if v.picked and v.removed then
        F:Reopened(q,true)
        v=lookup(r,g,q)
    end
    if not v or v.picked then return end
    local state=mode.."."..id
    if v.sources[state] then return end
    basis(r,g,q,v)
    if F:EvidenceRow(r,g,i,q,"source",state) then
        v.sources[state]=true
        local here=read(C_Map and C_Map.GetBestMapForUnit,"player")
        if id==targets[q].npc and here==targets[q].map then
            v.match=true
            v.stale=nil
        else v.conflict=true end
    end
end
function W:RefreshOffer() inspect("offer") end
-- A review can start after QUEST_DETAIL fired. Only observe a currently
-- visible matching detail panel. Never replay a closed or accepted offer.
function W:OpenDetailAtStart(g,i)
    local q=F.cases[g.id] and F.cases[g.id][i]
    if not q or detail~=q or read(GetQuestID)~=q then return end
    local panel=QuestFrameDetailPanel
    if not panel or read(panel.IsVisible,panel)~=true or not self:AtGiver(g,i) then return end
    inspect("detail")
end
E:OnGameEvent("GOSSIP_SHOW","CampaignEvidence",function() clearDetail();inspect("offer",true) end)
E:OnGameEvent("QUEST_DETAIL","CampaignEvidence",function()
    local id=read(GetQuestID)
    detail=targets[id] and npc()==targets[id].npc and id or nil
    inspect("detail")
end)
local function status(r,q)
    local v=r.evidence[q]
    if type(v)=="table" and v.interrupted then return "Pickup interrupted" end
    if type(v)=="table" and v.unlinked then return "Missing giver evidence" end
    if r.handed[q] then return "Hand-in recorded" end
    if type(v)=="table" then
        if v.picked then return "Pickup recorded" end
        if v.conflict then return "Check giver" end
        if v.match then return "Offer recorded" end
        if v.stale then return "Recheck offer" end
        if v.meeting then return "Giver visited" end
    end
    if r.states[q]=="flagged" then return "Prior flag only" end
    if r.states[q]=="done" then return "Earlier hand-in" end
    return r.visited[q] and "Visited" or "Pending"
end
function W:Detail(row,r,q)
    local v=r.evidence[q]
    local t=targets[q]
    if not t then return end
    row(t.giver.."  /  NPC #"..t.npc.."  /  "..status(r,q))
    if type(v)=="table" and v.unlinked then
        row("Keep your accepted quest. The visit needs a fresh giver check on an eligible character.")
    elseif type(v)=="table" and v.stale then
        row("Reopen this quest with the giver before accepting. The earlier offer is out of date.")
    end
    if type(v)=="table" and v.conflict then row("Giver or map differs. Verify the exact quest and location.") end
    if type(v)=="table" and v.meeting and not v.match and not v.picked then
        row("Giver visited. Quest missing from the list. Check the dialogue and requirements before reporting.")
    end
    if #t.refs>0 then
        local n=0
        local first
        for _,id in ipairs(t.refs) do
            if E.CampaignAudit:Evidence(id)=="done" then n=n+1
            else first=first or id end
        end
        row(("Earlier quests  /  %d of %d completed%s"):format(n,#t.refs,first and ("  /  Review #"..first) or ""))
    end
end

-- Only inspect the recorded faction. Never load a chapter to build this list.
local function available(log)
    return log==F:Active() and not E.FoundationRecovery.closed and not E.CampaignAudit:Hidden()
        and not (InCombatLockdown and InCombatLockdown())
end
local function guidance(r,q)
    local v=r.evidence[q]
    if type(v)=="table" and v.unlinked then
        return "Keep this quest. A fresh offer was missing before pickup. Review this visit separately."
    end
    if type(v)=="table" and v.interrupted then
        return "Quest removed and picked up again. Review the new visit separately. Keep any accepted quest."
    end
    if r.handed[q] then return "Review the visit, giver, pickup and hand-in together in the field kit." end
    if type(v)=="table" then
        if v.conflict or v.reported then return "Verify the giver and map. Retry the open pickup in First playable review." end
        if v.picked then return "Finish this quest and record your own hand-in." end
    end
    local state=E.CampaignAudit:Evidence(q)
    if state=="done" then return "Earlier completion only. Recheck on a character still eligible for this pickup." end
    if state=="held" or state=="ready" then return "Already in your log. Keep the quest. A missing acceptance needs separate evidence." end
    if state=="failed" or state=="verify" then return "Check the game log and quest status before continuing." end
    if type(v)=="table" and v.match then return "Giver observed. Check eligibility and accept in game if offered." end
    if type(v)=="table" and v.stale then return "Reopen this quest at the giver before accepting. The earlier offer is out of date." end
    return "At the campaign pickup, open the exact quest with this giver before accepting."
end
local function inspectCheck(row,open,r,guide,step)
    if not guide or not guide:find("_"..r.side:lower().."_",1,true) then return end
    local q=F.cases[guide] and F.cases[guide][step]
    local t=targets[q]
    if not t then return end
    row(t.title.."  /  #"..q.."  /  "..r.side)
    row("Step "..step.."  /  Map #"..t.map.."  /  "..status(r,q))
    row(t.giver.."  /  NPC #"..t.npc)
    row(guidance(r,q))
    if #t.refs>0 then
        local observed=0
        for _,id in ipairs(t.refs) do if r.states[id]=="done" then observed=observed+1 end end
        row(("Earlier hand-ins personally observed  /  %d of %d"):format(observed,#t.refs))
    end
    local hint=E.CampaignSources:Hint({faction=r.side},{questId=q})
    if hint then row(hint) end
    local s,i,g=E:GetActiveStep()
    if g and g.id==guide and i==step and s==g.steps[i] and s.questId==q and not g.imported then
        local block=E.CampaignIntelligence:Block(g,i)
        if block and block.text then row(block.text) end
        local exact=W:AtGiver(g,i)
        if exact then row(exact) end
        row("Review active chain",function()
            local current,n,chapter=E:GetActiveStep()
            if available(r) and current==s and n==step and chapter==g and not E.reviewGuide then E.CampaignChains:Open() end
        end)
    end
    local v=r.evidence[q]
    if #t.refs>0 then row("Earlier quests  /  Current log  /  Last recorded at pickup check") end
    for _,id in ipairs(t.refs) do
        local seen=type(v)=="table" and type(v.refs)=="table" and v.refs[id]
        row("#"..id.."  /  "..E.CampaignAudit:Evidence(id).."  /  "..(type(seen)=="string" and seen or "unseen"))
    end
    row("First playable review",function() if available(r) then open("playtest") end end)
end
-- Follow only registered headers. A preview may not load, select, skip
-- or mark a chapter. Later checks remain provisional until the real offer.
function W:NextCheck(g,i,side)
    if not g or g.imported or type(i)~="number" or i<1 or g.faction~=side
        or (side~="Alliance" and side~="Horde") or not E.CampaignJourney:Managed(g) then return end
    local id,seen=g.id,{}
    for hop=1,10 do
        if not id or seen[id] or not id:find("_"..side:lower().."_",1,true) then return end
        seen[id]=true
        local info=hop==1 and g or E.Chapters and E.Chapters:Info(id)
        if not info or info.state=="failed" then return end
        local first,q
        for step,n in pairs(F.cases[id] or {}) do
            if step>=i and (not first or step<first) then first,q=step,n end
        end
        if first then return id,first,q end
        id,i=info.nextGuideId,1
    end
end

function W:Preview(row,g,i)
    if not AetherGuideCharDB or AetherGuideCharDB.campaignField or E.reviewGuide then return end
    if E.CampaignAudit:Hidden() then
        row("Quest details hidden. Start a personal review before a pickup to capture it.")
        return
    end
    local _,_,side=E.StepChecks.PlayerIdentity()
    local save=AetherGuideCharDB.guideProgress
    local anchor=g and save and save[g.id]
    local start=type(anchor)=="number" and anchor>0 and anchor<i and anchor or i
    local id,step,q=self:NextCheck(g,start,side)
    local t=targets[q]
    if not t then
        row("No upcoming check found on the available route. Keep your current objective.")
        return
    end
    local zone=id:match("campaign_%a+_(%a+)_") or "Zephras"
    zone=zone=="shendralas" and "Shen'dralas" or zone:gsub("^%l",string.upper)
    row(("Planned check  /  %s  /  Step %d  /  #%d"):format(zone,step,q))
    row(t.title.."  /  "..t.giver.."  /  NPC #"..t.npc.."  /  Map #"..t.map)
    if id==g.id and step<i then row("Check the earlier saved step before assuming this pickup was missed.") end
    local state=E.CampaignAudit:Evidence(q)
    if state=="done" then
        row("Completion already recorded. Use an eligible character to review the original pickup.")
    elseif state=="held" or state=="ready" or state=="failed" then
        row("Keep the quest. A later recording cannot reconstruct the original pickup.")
    else
        if #t.refs>0 then
            local refs={}
            for _,n in ipairs(t.refs) do refs[#refs+1]="#"..n end
            row("Start before these earlier hand-ins when possible  /  "..table.concat(refs,", "))
        end
        row("Check the actual offer in game. Start recording before accepting and keep your own hand-in.")
    end
end
E.ActivityPages.questChecks=function(page,rows,open)
    if E.ConnectedTrip then return E.ActivityPages.trip(nil,rows,open) end
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    if not AetherGuideCharDB or E.saveBlocked or E.FoundationRecovery.closed
        or (InCombatLockdown and InCombatLockdown()) then row("Review after loading and outside combat.");return end
    local r=F:Active()
    if r then
        if page and page:find(":",1,true) then
            local name,index=page:match("^questChecks:([%w_]+):(%d+)$")
            if available(r) then inspectCheck(row,open,r,name,tonumber(index)) end
            row("Back to faction checks",function() open("questChecks") end)
            return
        end
        F:Summary(row)
        local s,i,g=E:GetActiveStep()
        local q=g and F.cases[g.id] and F.cases[g.id][i]
        local hidden=E.CampaignAudit:Hidden()
        if q and s and s.questId==q and not hidden then
            W:Detail(row,r,q)
            row("Review current quest chain",function()
                local step,n,chapter=E:GetActiveStep()
                if available(r) and step==s and n==i and chapter==g and not E.reviewGuide then E.CampaignChains:Open() end
            end)
        end
        if hidden then row("Quest details hidden by spoiler settings.")
        else
            local entries={}
            for name,checks in pairs(F.cases) do
                if name:find("_"..r.side:lower().."_",1,true) then
                    for step,id in pairs(checks) do
                        local zone=name:match("campaign_%a+_(%a+)_") or "skyborne"
                        entries[#entries+1]={step=step,id=id,zone=zone,guide=name}
                    end
                end
            end
            local order={skyborne=1,stonetalon=2,shendralas=3,riverglades=4,hyjal=5}
            table.sort(entries,function(a,b)
                if a.zone==b.zone then return a.step<b.step end
                return (order[a.zone] or 6)<(order[b.zone] or 6)
            end)
            for _,x in ipairs(entries) do
                local zone=x.zone:gsub("^%l",string.upper)
                local pageID="questChecks:"..x.guide..":"..x.step
                row(("%s %d  /  #%d  /  %s"):format(zone,x.step,x.id,status(r,x.id)),function()
                    if available(r) then open(pageID) end
                end)
            end
        end
        row("Only your own quest events count. A hand-in still needs review.")
    else
        F:Summary(row)
        local s,i,g=E:GetActiveStep()
        if not AetherGuideCharDB.campaignField and s and g and not g.imported and E.CampaignJourney:Managed(g) then
            W:Preview(row,g,i)
        end
        row("Start or resume a personal review to inspect this character's checks.")
    end
    row("First playable review",function() open("playtest") end)
    row("Back to Journey",function() open("journey") end)
end
