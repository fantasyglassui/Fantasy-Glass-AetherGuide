-- Campaign 4. Inspect the selected path on demand. A route cursor,
-- an optional skip and an XP reference are never evidence of a hand-in.
local E=AetherGuide
local A={}
E.CampaignAudit=A

local function call(fn,q)
    if type(fn)~="function" then return end
    local ok,v=pcall(fn,q)
    if ok then
        v=E.Plain(v)
        if type(v)=="boolean" then return v end
    end
end
function A:Evidence(q)
    if E.completedQuests and E.completedQuests[q] then return "done" end
    local log=C_QuestLog
    local done=call(log and log.IsQuestFlaggedCompleted,q)
    if done then return "done" end
    local held=call(log and log.IsOnQuest,q)
    if held then
        if E.CampaignRecovery:Failure(q) then return "failed" end
        if call(log.ReadyForTurnIn or log.IsComplete,q) then return "ready" end
        return "held"
    end
    if done==false and held==false then return "open" end
    return "verify"
end
function A:Conflict(q,side)
    if E.CampaignEligibility then return E.CampaignEligibility:Conflict(q,side) end
    local ref=E.GuideQuality and E.GuideQuality.Reference and E.GuideQuality:Reference(q)
    if not ref then return false end
    return (ref.side=="H" and side=="Alliance") or (ref.side=="A" and side=="Horde")
end
function A:Hidden()
    return E:GetSetting("storyPreview")=="hidden" or E:GetSetting("campaignHideLeads")==true
end
E:RegisterSetting({key="campaignHideLeads",section="quests",default=false,
    label="Hide zone quest spoilers",tooltip="Hide names and locations for untaken leads in Journey's zone review. Counts and hazard warnings stay visible."})
local function marker(s)
    if not s then return "No applicable steps" end
    if s.gameWaypoint then return s.action.."  /  Game waypoint" end
    if not (s.zoneMapId and s.x and s.y) then return s.action.."  /  Manual directions" end
    local scale=s.coordUnit=="normalized" and 100 or 1
    return ("%s  /  Map %d  /  %.1f, %.1f"):format(s.action,s.zoneMapId,s.x*scale,s.y*scale)
end
local function familyList(g)
    local catalog=E.CampaignCatalog
    if not (catalog and catalog.order and catalog.byId) then return end
    local id=E.CampaignJourney:IsStarter(g) and g.nextGuideId or g.id
    local tail=id and id:match("^campaign_(.*)")
    if not tail then return end
    local names={}
    for _,f in ipairs(catalog.order) do
        if catalog.byId[f.."_"..tail]==f or (f=="gather" and
            (catalog.byId["mining_"..tail] or catalog.byId["herbalism_"..tail])) then names[#names+1]=f end
    end
    return table.concat(names,", ")
end
function A:Chapter(g)
    if not g or not E.CampaignJourney:Managed(g) then return end
    local a={total=0,done=0,skipped=0,verified=0,disputed=0,issues={},travel=0,maps={},items={},leads={},carry={}}
    local quests,seen,item={},{},{}
    for i,s in ipairs(g.steps) do
        if E:IsStepApplicable(s) then
            a.first=a.first or i
            a.last=i
            if E:IsStepSkipped(g.id,i) then a.skipped=a.skipped+1 end
            if s.zoneMapId and not seen[s.zoneMapId] then
                seen[s.zoneMapId]=true;a.maps[#a.maps+1]=s.zoneMapId
            end
            if s.action=="TRAVEL" or s.action=="FLY" or s.action=="HEARTH" then a.travel=a.travel+1 end
            if s.item and not item[s.item] then
                item[s.item]=true;a.items[#a.items+1]=s.item
            end
            local q=s.questId
            if q then
                if not quests[q] then
                    quests[q]={first=i,q=q}
                    a.leads[#a.leads+1]=quests[q]
                end
                quests[q][s.action]=i
            end
        end
    end
    for _,record in ipairs(a.leads) do
        local q=record.q
        local state=self:Evidence(q)
        record.state=state
        if record.TURNIN then
            a.total=a.total+1
            if state=="done" then a.done=a.done+1 end
            if state~="verify" then a.verified=a.verified+1 end
        end
        if state~="done" then
            if record.ACCEPT and state=="open" and g.steps[record.ACCEPT].excl then
                for _,other in ipairs(g.steps[record.ACCEPT].excl) do
                    if self:Evidence(other)=="done" then record.closed=other;break end
                end
            end
            if record.closed then
                if record.TURNIN then a.total=a.total-1;a.verified=a.verified-1 end
                record.issue="Closed by a different hand-in"
            elseif not record.ACCEPT and state=="open" then record.issue="Check earlier pickup"
            elseif state=="failed" then record.issue="Review failed quest"
            elseif state=="verify" then record.issue="Check quest log"
            elseif state=="open" and self:Conflict(q,g.faction) then
                record.issue="Verify faction with giver"
                if record.TURNIN then
                    a.disputed=a.disputed+1
                    a.total=a.total-1
                    a.verified=a.verified-1
                end
            end
            if record.issue then a.issues[#a.issues+1]=record end
            if record.ACCEPT and not record.TURNIN and not record.closed then a.carry[#a.carry+1]=record end
        end
    end
    a.families=familyList(g)
    return a
end

-- Retain the original endpoints while removing stops with positive personal
-- evidence. Never jump across unknown state, exclusions or protected actions.
function A:Remaining(g,entries)
    local out={}
    for k,e in ipairs(entries) do
        local s=g.steps[e.index]
        if not s or (k>1 and s.section) or E.CampaignIntelligence:Barrier(s) or
            E:IsStepSkipped(g.id,e.index) or not E:IsStepApplicable(s) then return end
        local state=self:Evidence(s.questId)
        if state=="verify" or state=="failed" then return end
        local passed=state=="done" or (s.action=="ACCEPT" and (state=="held" or state=="ready"))
        if not passed then
            if not E.GuideOptimization:LiveReady(g,e) or E.CampaignIntelligence:Block(g,e.index) then return end
            out[#out+1]=e
        elseif k==1 then return end
    end
    if #out>=2 then return out end
end
function A:SafeExit(g,index)
    local s=g.steps[index]
    if not s or not E:IsStepApplicable(s) or E:IsStepSkipped(g.id,index) then return false end
    if s.choice or s.class or s.gameWaypoint or s.warn or s.risk or s.optional or s.escort or s.elite or s.timed or s.timer
        or s.protected or s.dungeon or s.indoor or s.floor or s.transport or s.manualEntrance
        or s.action=="FLY" or s.action=="HEARTH" then return false end
    return true
end
E.ActivityPages.audit=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local s,i,g=E:GetActiveStep()
    local a=A:Chapter(g)
    if not a then row("Choose a standard campaign or starter chapter first.")
    else
        row(g.title.."  /  Levels "..tostring(g.minLevel or "?").." to "..tostring(g.maxLevel or "?"))
        for _,line in ipairs(E.Branches:DescribeChoices(g)) do row(line) end
        row("Saved step  /  "..i.."  /  "..E.LevelingProfiles:Current().name)
        row(("Personal hand-ins on this path  /  %d of %d"):format(a.done,a.total))
        if a.disputed>0 then row("Outside that count  /  "..a.disputed.." faction checks") end
        if a.verified<a.total then row("Check quest log  /  "..(a.total-a.verified).." unverified") end
        row(a.travel.." travel actions  /  "..a.skipped.." skipped steps")
        local n=UnitLevel and UnitLevel("player")
        if n and g.minLevel and n<g.minLevel then row("Below entry level. Review earlier work before travelling.")
        elseif n and g.maxLevel and n>g.maxLevel then row("Above chapter range. Review pending unlocks before moving on.") end
        if s and s.warn then row("Warning  /  "..tostring(s.warn)) end
        if s and s.questId then row("Check current requirement",function() E.CampaignRecovery:Open() end) end
        local hidden=A:Hidden()
        if not hidden then
            row("Entry  /  "..marker(g.steps[a.first]))
            row("Exit  /  "..marker(g.steps[a.last]))
            if #a.items>0 then row("Quest-starting items  /  "..table.concat(a.items,", ")) end
        end
        if E.CampaignEligibility then E.CampaignEligibility:Carry(row,g) end
        row("Onward  /  "..(g.nextGuideId or "Review your level 60 goals"))
        for _,r in ipairs(a.carry) do
            row("Hand-in outside this path  /  "..(hidden and "Check log" or "#"..r.q).."  /  "..r.state)
        end
        for _,r in ipairs(a.issues) do row(r.issue.."  /  "..(hidden and "Check log" or ("#"..r.q.." at step "..r.first))) end
        if a.families then row("Matching chapter families  /  "..a.families) end
        row("Review zone coverage",function() E.CampaignZones:Open() end)
        row("Compare paths and skips",function() E.CampaignRouteReview:Open(g) end)
    end
    row("Return to Journey",function() open("journey") end)
end
