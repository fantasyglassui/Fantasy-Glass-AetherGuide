-- Optional, character-local field notes for the first playable review.
-- Only the server or this character's own log can supply a quest state.
-- No observation is consumed as a receipt, an instruction or release approval.
local E=AetherGuide
local F={limit=1600}
E.CampaignField=F
local cases={
    campaign_alliance_hyjal_55_60={[53]=90865,[324]=90647,[326]=92169,[329]=92833,[332]=99670,[334]=93848},
    campaign_alliance_riverglades_37_42={[288]=97332},
    campaign_alliance_shendralas_48={[14]=93606},
    campaign_horde_hyjal_55_60={[201]=95793,[284]=96833,[311]=90647,[313]=92169,[316]=92833,[319]=99670,[321]=93848},
    campaign_horde_riverglades_37_42={[140]=95424,[141]=95425,[187]=95183,[190]=95417,[196]=94972,[237]=97332},
    campaign_horde_shendralas_48={[14]=93606},
    campaign_horde_stonetalon_20_30={[87]=874,[140]=873},
    starter_skyborne_zephras_horde_1_12={[92]=92551},
}
local related={[881]=true,[94727]=true,[95602]=true,[91881]=true,[90865]=true,[92335]=true,[92551]=true,[92612]=true,[93341]=true,[93404]=true,[93594]=true,[93601]=true,[93604]=true,[93773]=true,[95006]=true,[95418]=true,[95420]=true,[95427]=true,[95601]=true,[95793]=true,[96209]=true,[96833]=true,[96930]=true,[96931]=true,[97328]=true,[97329]=true,[97331]=true}

F.cases=cases
local sides={Alliance={},Horde={}}
for id,rows in pairs(cases) do
    local set=sides[id:find("_horde") and "Horde" or "Alliance"]
    for _,q in pairs(rows) do set[q]=true end
end
local function positive(n)
    return type(n)=="number" and n>0 and n%1==0 and n<100000000
end
local function tag(v)
    return type(v)=="string" and #v<=96 and v:match("^[%w_%.=;%-]+$") and v or "-"
end
local function identity()
    local class,race,side=E.StepChecks.PlayerIdentity()
    if sides[side] and tag(class)~="-" and tag(race)~="-" then return side,class,race end
end
local function valid(r)
    if type(r)~="table" or r.build~="campaign.23" or type(r.enabled)~="boolean"
        or type(r.records)~="table" or #r.records>F.limit or type(r.states)~="table"
        or type(r.evidence)~="table" or type(r.visited)~="table" or type(r.handed)~="table" then return false end
    local side,class,race=identity()
    return side and side==r.side and class==r.class and race==r.race
end
-- Module registration is fixed for this login. Cache only success, never
-- a failure seen while the content folder is still loading.
local expected="@project-version@"
local matched
function F:BundleIssue()
    if expected:sub(1,1)~="@" and (not E.FileCheck or E.FileCheck.build~=expected) then
        return "The engine and recorder builds differ. Check both AetherGuide folders."
    end
    if not E.FileCheck then return nil end
    if not E.FileCheck.BundleIssue then return "Incomplete engine. Check both AetherGuide folders." end
    if matched then return nil end
    local issue=E.FileCheck:BundleIssue()
    if not issue then matched=true end
    return issue
end
local function active()
    if E.ConnectedTrip then return end
    local c=AetherGuideCharDB
    local r=c and c.campaignField
    if r and not E.saveBlocked and valid(r) and r.enabled and not r.full and not F:BundleIssue() then return r end
end
local function read(fn,...)
    if not fn then return end
    local ok,v=pcall(fn,...)
    if ok then return E.Plain(v) end
end
local function level()
    local n=read(UnitLevel,"player")
    return positive(n) and n<=60 and n or 0
end
local function path(g)
    return g and tag(E.Branches:PathKey(g)) or "-"
end
local function focus()
    local s,i,g=E:GetActiveStep()
    if g and not g.imported and E.CampaignJourney:Managed(g) then return g,i,s end
end
local function match(r,q)
    if not positive(q) then return false end
    if E.CampaignEvidence and E.CampaignEvidence:Earlier(r.side,q) then return true end
    if q==90865 or q==91881 then return r.side=="Alliance" end
    if q==94727 or q==95602 then return r.side=="Horde" end
    return sides[r.side][q] or (related[q] and (r.side=="Horde" or
        (q~=95601 and q~=95427 and q~=95418 and q~=95420 and q~=881 and q~=92551 and q~=95793 and q~=96833)))
end
local function sample()
    local ts=read(GetServerTime) or read(time) or 0
    if type(ts)~="number" or ts<0 or ts>=1e11 or ts%1~=0 then ts=0 end
    local xp,cap=read(UnitXP,"player"),read(UnitXPMax,"player")
    if not positive(cap) or not (xp==0 or positive(xp)) or xp>cap then xp,cap=0,0 end
    return read(C_Map and C_Map.GetBestMapForUnit,"player"),ts,xp,cap,level()
end
local function missing(m,ts,cap,lvl)
    if not positive(m) then return "map" end
    if ts==0 then return "time" end
    if not positive(lvl) then return "level" end
    if lvl<60 and cap==0 then return "XP" end
end
function F:MissingReading()
    local m,ts,_,cap,lvl=sample()
    return missing(m,ts,cap,lvl)
end
-- A full run needs a usable opening record. Keep later investigations available.
function F:StartStatus(g,i)
    local m,ts,xp,cap,lvl=sample()
    local full,why=E.CampaignJourney:ReviewStart(g,i,m)
    local gap=missing(m,ts,cap,lvl)
    if gap and (full or (g and g.id:match("^starter_") and i==1 and lvl<=1)) then
        return false,"Waiting for "..gap..". Refresh before the first starter task.",true
    end
    if full and (lvl~=1 or not AetherGuideCharDB.guideProgress or AetherGuideCharDB.guideProgress[g.id]~=1) then
        return false,"Verify saved starter step 1 before beginning this run.",true
    end
    return full,why,false,{map=m,ts=ts,xp=xp,cap=cap,lvl=lvl}
end
local function record(r,kind,g,i,q,state,lvl,startSample)
    if not r or r.full then return end
    if #r.records>=F.limit then r.full=true;r.enabled=false;return end
    if E.CampaignEvidence and (kind=="pause" or kind=="exit" or kind=="switch" or kind=="branch"
        or kind=="away" or kind=="shift" or kind=="reload") then E.CampaignEvidence:Cancel() end
    local s=g and g.steps[i]
    local m,ts,xp,cap,raw
    if startSample then
        m,ts,xp,cap,raw=startSample.map,startSample.ts,startSample.xp,startSample.cap,startSample.lvl
    else m,ts,xp,cap,raw=sample() end
    if kind=="arrival" then
        local t=g and g.steps[i]
        if not t or not positive(m) or (positive(t.zoneMapId) and t.zoneMapId~=m) then return end
        if r.fromStart and missing(m,ts,cap,raw) then return end
    end
    local profile=E.LevelingProfiles and E.LevelingProfiles:Current()
    local name=profile and profile.base
    if name and profile.name~=name then name="Custom_"..name end
    -- The server event may arrive just before UnitLevel catches up. Retain
    -- both values. Never invent a missing level event from a later sample.
    local sync=F.sync
    if not lvl and sync and sync.r==r then
        if raw==sync.n-1 and raw>0 and ts>=sync.time and ts-sync.time<=2 then
            lvl=sync.n
        else F.sync=nil end
    end
    if kind=="level" then
        F.sync=ts>0 and raw>0 and raw==lvl-1 and {r=r,n=lvl,time=ts} or nil
    end
    local effective=lvl or raw
    -- Smart order can display a later task while the earlier route position
    -- remains open. Never substitute the focused step for a missing save.
    local db=AetherGuideCharDB
    local anchor=g and db and type(db.guideProgress)=="table" and db.guideProgress[g.id]
    if not positive(anchor) or anchor>#g.steps+1 then anchor=0 end
    local row=table.concat({"AG23",#r.records+1,kind,r.side,r.class,r.race,effective,
        positive(m) and m or 0,g and tag(g.id) or "-",positive(i) and i or 0,
        tag(s and s.action),positive(q) and q or 0,tag(state),ts,path(g),s and positive(s.questId) and s.questId or 0,
        s and positive(s.zoneMapId) and s.zoneMapId or 0,xp,cap,anchor,tag(type(name)=="string" and name:gsub(" ","_")),raw},"|")
    r.records[#r.records+1]=row
    if E.CampaignEvidence then E.CampaignEvidence:Boundary(r,kind,q,state,m) end
    local t=r.progress
    if type(t)=="table" then
        -- Indexes for player feedback only. The desktop reader compares
        -- the actual rows without trusting these saved hints.
        if kind=="logout" and state=="step" then
            t.pendingSave=#r.records
        elseif kind=="reload" then
            if t.pendingSave and state=="step" then t.returnSeen=#r.records end
            t.pendingSave=nil
        elseif kind~="zone" then t.pendingSave=nil end
        if kind=="level" then
            if effective~=t.level+1 then t.gap=true end
            t.level=effective;t.events=t.events+1
        elseif effective~=t.level or kind=="pause" or kind=="shift" or kind=="switch" or kind=="away" then
            t.gap=true
        end
        if r.fromStart and (kind=="entry" or kind=="exit") then
            local gap=missing(m,ts,cap,effective)
            if gap and not t.firstGap then
                t.firstGap={row=#r.records,kind=kind,reading=gap}
                t.gap=true
            end
        end
        -- Only a reminder for the playtest panel. The desktop review
        -- independently checks both rows and the authored route.
        local a=t.arrivalTask
        if kind=="entry" then
            t.entries=t.entries+1
            t.arrivalTask=nil
        elseif kind=="arrival" then
            local source=r.crossing and r.crossing.source
            if type(source)=="string" and (source:match("^starter_") or g.id=="campaign_horde_stonetalon_20_30") then
                t.arrivalTask={guide=g.id,step=i,path=path(g),map=m,quest=q}
            end
        elseif kind=="exit" then
            t.arrivalTask=nil
        elseif type(a)=="table" and not a.restored then
            local same=g and g.id==a.guide and i==a.step and path(g)==a.path and q==a.quest
                and m==a.map and positive(anchor) and state=="step" and positive(effective)
                and type(ts)=="number" and ts>0
            if kind=="logout" and same then
                a.save={anchor=anchor,level=effective,profile=name,time=ts}
            elseif kind=="reload" then
                local b=a.save
                if same and type(b)=="table" and b.anchor==anchor and b.level==effective
                    and b.profile==name and type(b.time)=="number" and b.time<=ts then a.restored=true
                else a.retry=true end
                a.save=nil
            elseif kind~="zone" then a.save=nil end
        end
        if kind=="arrival" then t.arrivals=t.arrivals+1 end
        if kind=="exit" then t.exits=t.exits+1 end
    end
    if #r.records==F.limit then r.full=true;r.enabled=false end
    return true
end
-- Observe committed player actions only. A different smart focus, a
-- preview and a manual travel instruction are not proof of a skipped quest.
E:RegisterCallback("CAMPAIGN_MANUAL",function(g,i,mode,target,linked)
    local r=active()
    if not r or not g or g.id~=r.guide or r.away or r.exited or r.classVisit
        or g.imported or not g.steps[i] or path(g)~=r.path or E.reviewGuide then return end
    local found,optional=false,false
    local function note(j,reason)
        local s=g.steps[j]
        if not s or not E:IsStepApplicable(s) then return end
        local watched=cases[g.id] and cases[g.id][j]
        if found and not watched then return end
        local enforced=reason=="level"
        local testable=s.questId or s.action=="GRIND"
        if not enforced and testable and E.StepChecks.IsStepComplete(s,j,g) then return end
        if not enforced and not testable and (reason=="next" or reason=="jump") then return end
        local tag=(s.optional and not enforced) and "optional" or "review"
        if optional and tag=="optional" and not watched then return end
        if record(r,"manual",g,j,s.questId,reason.."."..tag) then
            if tag=="review" then found=true else optional=true end
            r.manual=(tonumber(r.manual) or 0)+1
            if watched and E.CampaignEvidence then E.CampaignEvidence:Cancel(watched) end
        end
    end
    if mode=="jump" then
        for j=i,math.min(#g.steps,target-1) do
            if not E:IsStepSkipped(g.id,j) then note(j,mode) end
        end
    else
        note(i,mode)
        for _,j in ipairs(linked or {}) do note(j,"linked") end
    end
end)
-- These observations have a fixed target. Only the separate quest event
-- handler below can record a personal hand-in.
function F:EvidenceRow(r,g,i,q,kind,state)
    if r~=active() or not g or r.guide~=g.id or r.exited or r.away or path(g)~=r.path then return end
    local target=cases[g.id] and cases[g.id][i]
    if not target or not r.visited[target] or not g.steps[i] or g.steps[i].questId~=target then return end
    if kind=="source" or kind=="pickup" or kind=="meeting" then
        if q~=target then return end
    elseif kind~="basis" then return end
    return record(r,kind,g,i,q,state)
end
local function observe(r,q,state,g,i)
    if not match(r,q) or (r.states[q]=="done" and state~="done") or state=="verify" or state=="open" or r.states[q]==state then return end
    if record(r,"quest",g,i,q,state) then
        r.states[q]=state
        if state=="done" and r.visited[q] then r.handed[q]=true end
    end
end
-- Removal is also sent during an ordinary turn-in. Wait for evidence of
-- another acceptance or a new offer before separating the two attempts.
function F:Removed(q)
    local r=active()
    local v=r and r.evidence[q]
    if type(v)=="table" and v.picked and not r.handed[q] then v.removed=true end
end
function F:Reopened(q,fromOffer)
    local r=active()
    local v=r and r.evidence[q]
    if type(v)~="table" or not v.removed or not v.picked or r.handed[q] then return end
    local g,i,s=focus()
    if fromOffer and E.CampaignAudit:Evidence(q)~="open" then return end
    observe(r,q,"absent",g,i)
    v.interrupted=true
    if not fromOffer or not s or r.exited or r.away or E.reviewGuide or E:IsPaused() or E.JourneyState:IsOnHold()
        or v.guide~=g.id or v.step~=i or g.steps[i]~=s or s.questId~=q or s.action~="ACCEPT"
        or v.path~=E.Branches:PathKey(g) or E:IsStepSkipped(g.id,i) or not E:IsStepApplicable(s) then return end
    if record(r,"check",g,i,q,"reopened") then E.CampaignEvidence:Visit(r,g,i,q) end
end
local function scan(r,g,i)
    if not g then return end
    local q=cases[g.id] and cases[g.id][i]
    local repair=AetherGuideCharDB.campaignRepair
    local function inspect(id)
        if match(r,id) then
            local state=E.CampaignAudit:Evidence(id)
            if state=="open" and E.CampaignSources:Offer(id) and r.states[id]~="done" then observe(r,id,"offered",g,i) end
            if state=="open" and (r.states[id]=="held" or r.states[id]=="ready" or r.states[id]=="failed") then
                observe(r,id,"absent",g,i)
            else observe(r,id,state=="done" and "flagged" or state,g,i) end
        end
    end
    inspect(q)
    if r.side=="Horde" and repair and repair.quest==95601 then inspect(95417) end
    if repair and repair.quest~=q then inspect(repair.quest) end
end
local function saveLast(r,g)
    if r.guide~=g.id or not positive(r.step) then return end
    local s=g.steps[r.step]
    if not s or not s.questId or E:IsStepSkipped(g.id,r.step) then return end
    local state=E.CampaignAudit:Evidence(s.questId)
    if state=="done" or (s.action=="ACCEPT" and (state=="held" or state=="ready"))
        or (s.action=="COMPLETE" and state=="ready") then
        r.lastStep,r.lastState=r.step,state
    end
end
-- Save a final observation while the chapter is still loaded. A fresh
-- engine must independently publish the same cursor after startup.
local function sessionState()
    local r=AetherGuideCharDB and AetherGuideCharDB.campaignRepair
    if not r then return "step" end
    return (r.watch and "watch" or "point").."."..r.action.."."..r.quest
end
-- The class guide owns its cursor. Only keep the class quest and step
-- beside the exact saved campaign task, never a second progression save.
local function classSide(r,g,i)
    local t=E.ClassProgression and E.ClassProgression:Trip()
    if not t or not g or g.imported or g.id~=t.destination or t.id~=r.guide
        or t.index~=r.step or not positive(t.quest) or not positive(i)
        or g.id~="pack_dc_class_"..r.class:lower().."_"..r.side:lower()
        or not g.steps[i] or g.steps[i].questId~=t.quest
        or t.profile~=E.LevelingProfiles:Current().name or tag(t.branch)~=r.path then return end
    return t
end
function F:CloseSession()
    local r=active()
    if r and self.session==r and not r.exited and not r.away and not E.reviewGuide then
        local g,i,s=focus()
        if r.classVisit then
            local _,n,other=E:GetActiveStep()
            local t=classSide(r,other,n)
            if t and t.quest==r.classVisit then record(r,"class",nil,nil,t.quest,"save."..n)
            else record(r,"away",nil,nil,nil,"review");r.away=true end
        elseif s and g.id==r.guide and i==r.step and path(g)==r.path then
            record(r,"logout",g,i,g.steps[i].questId,sessionState())
        end
    end
    self.session=nil
    self.sync=nil
end
local function cursor(r,g,i,kind,startSample)
    local s=g.steps[i]
    if not s then return end
    if r.guide~=g.id then
        r.crossing=nil
        if r.exited then
            r.crossing={source=r.guide,guide=g.id,i=i,path=path(g),quest=s.questId}
            kind="entry"
        end
        r.lastStep,r.lastState=nil,nil
        if r.guide and not r.exited then record(r,"switch",g,i,s.questId,"review") end
        kind=kind or "entry"
    elseif r.step~=i then
        if type(r.crossing)=="table" then r.crossing.expired=true end
        saveLast(r,g)
    end
    if r.guide==g.id and r.path~=path(g) then
        if type(r.crossing)=="table" then r.crossing.expired=true end
        record(r,"branch",g,i,s.questId,"review")
    end
    r.guide,r.step,r.path,r.exited=g.id,i,path(g),nil
    local q=cases[g.id] and cases[g.id][i]
    if kind then
        local state=kind=="reload" and sessionState() or s.questId and E.CampaignAudit:Evidence(s.questId) or "manual"
        record(r,kind,g,i,s.questId,state,nil,startSample)
    end
    if q and q==s.questId and r.check~=g.id.."/"..i then
        local b=E.CampaignIntelligence:Block(g,i)
        if record(r,"check",g,i,q,b and b.code or E.CampaignAudit:Evidence(q)) then
            r.visited[q]=true
            if E.CampaignEvidence then E.CampaignEvidence:Visit(r,g,i,q) end
        end
    end
    r.check=q and (g.id.."/"..i) or nil
    scan(r,g,i)
end
function F:Active() return active() end
-- The review UI may report an observation. It cannot write a quest receipt.
function F:Note(expected,kind,state)
    local r=active()
    if not r or r~=expected or E.reviewGuide or E.FoundationRecovery.closed or E:IsPaused()
        or E.JourneyState:IsOnHold() or (InCombatLockdown and InCombatLockdown()) then return false end
    local g,i,s=focus()
    if not s or g.id~=r.guide or i~=r.step or r.exited or r.away or path(g)~=r.path then return false end
    if kind=="arrival" then
        local t=r.crossing
        if type(t)~="table" or t.expired or t.guide~=g.id or t.path~=r.path or t.i~=i or t.quest~=s.questId
            or AetherGuideCharDB.campaignRepair or not positive(read(C_Map and C_Map.GetBestMapForUnit,"player"))
            or s~=g.steps[i] or s.virtual or E:IsStepSkipped(g.id,i) or not E:IsStepApplicable(s)
            or not (state=="walk" or state=="flight" or state=="mixed") then return false end
        if not record(r,kind,g,i,s.questId,state) then return false end
        r.crossing=nil
        return true
    elseif kind=="retry" then
        local q=s.questId
        local v=r.evidence[q]
        if not E.CampaignEvidence or s~=g.steps[i] or s.action~="ACCEPT" or not cases[g.id] or cases[g.id][i]~=q
            or type(v)~="table" or not (v.conflict or v.reported) or v.picked or r.handed[q]
            or AetherGuideCharDB.campaignRepair or E.CampaignAudit:Evidence(q)~="open"
            or not E:IsStepApplicable(s) or E:IsStepSkipped(g.id,i) then return false end
        if not record(r,"check",g,i,q,"retry") then return false end
        E.CampaignEvidence:Visit(r,g,i,q)
        E.CampaignEvidence:RefreshOffer()
        return true
    elseif kind=="issue" then
        if state=="missing_offer" then
            local q=cases[g.id] and cases[g.id][i]
            if not q or q~=s.questId or not r.visited[q] or AetherGuideCharDB.campaignRepair
                or E.CampaignAudit:Evidence(q)~="open" or E.CampaignSources:Offer(q) then return false end
        elseif state~="travel" and state~="safety" and state~="checkpoint" then return false end
    elseif kind=="decision" then
        if state~="declined" then return false end
    elseif kind=="supply" then
        if state~="armed" and state~="rejected" then return false end
    else return false end
    local added=record(r,kind,g,i,g.steps[i].questId,state)
    if added and kind=="issue" and state=="missing_offer" and type(r.evidence[s.questId])=="table" then
        r.evidence[s.questId].reported=true
    end
    return added
end
function F:Start(requireFull)
    if E.ConnectedTrip then return false end
    if self:BundleIssue() then return false end
    local c=AetherGuideCharDB
    if not c or c.campaignField~=nil or E.saveBlocked or E.FoundationRecovery.closed or E.reviewGuide
        or E:IsPaused() or E.JourneyState:IsOnHold() or (InCombatLockdown and InCombatLockdown()) then return false end
    local g,i,s=focus()
    local side,class,race=identity()
    if not g or not s or not side or g.faction~=side or level()==0 then return false end
    local full,why,wait,initial=self:StartStatus(g,i)
    if wait or (requireFull and not full) then return false,why end
    local r={build="campaign.23",side=side,class=class,race=race,enabled=true,records={},states={},evidence={},visited={},handed={},
        fromStart=full}
    r.progress={level=initial.lvl,events=0,entries=0,arrivals=0,exits=0}
    self.sync=nil
    c.campaignField=r
    self.session=r
    cursor(r,g,i,"start",initial)
    if r.check and E.CampaignEvidence and E.CampaignEvidence.OpenDetailAtStart then
        E.CampaignEvidence:OpenDetailAtStart(g,i)
    end
    return true
end
function F:Snapshot(kind)
    local r=active()
    if not r then return false end
    local g,i,s=focus()
    local q=s and s.questId
    local rep=AetherGuideCharDB.campaignRepair
    local state=rep and (rep.watch and "watch" or "detour") or (q and E.CampaignAudit:Evidence(q) or "manual")
    -- A return is allowed at any time. Store what actually changed on
    -- this leg, including watch-only legs and an unfinished return.
    if kind=="detour" or kind=="leg" or kind=="rejoin" then
        if not rep or not g or not E.CampaignRecovery:Matches(rep,g,i) then return false end
        state=(rep.watch and "watch" or "point").."."..rep.action.."."..E.CampaignAudit:Evidence(rep.quest)
    end
    if kind=="mark" and s and E.CampaignNavigation:Hold(s) then state="blocked" end
    local added=record(r,kind,g,i,rep and rep.quest or q,state)
    scan(r,g,i)
    return added
end
function F:Toggle()
    if E.ConnectedTrip then return false end
    local c=AetherGuideCharDB
    local r=c and c.campaignField
    if not r then return self:Start() end
    if not valid(r) or r.full or E.saveBlocked or E.FoundationRecovery.closed then return false end
    if r.enabled then
        self:Snapshot("pause")
        r.enabled=false
        self.sync=nil
        E:FireEvent("CAMPAIGN_FIELD_PAUSED")
    else
        r.enabled=true
        self:Snapshot("resume")
        local g,i,s=focus()
        if s then cursor(r,g,i) end
    end
    return true
end
local function changed(g,s,i)
    local r=active()
    if not r then return end
    if not g or g.imported or not E.CampaignJourney:Managed(g) then
        local t=not r.away and not r.exited and classSide(r,g,i)
        if t then
            if r.classVisit==t.quest then
                if F.session~=r then record(r,"class",nil,nil,t.quest,"resume."..i);F.session=r end
                return
            elseif not r.classVisit and F.session==r then
                local source=E:GetGuide(t.id)
                if source and source.steps[t.index] and path(source)==r.path and
                    E:StableStepIdentity(source.steps[t.index])==t.identity then
                    if record(r,"class",source,t.index,t.quest,"depart") then
                        r.classVisit=t.quest
                        E.CampaignEvidence:Cancel()
                    end
                    return
                end
            end
        end
        -- Anchor the story position to the separate, saved starter cursor.
        if g and not g.imported and g.id=="skyborne_"..r.side:lower().."_journey" and positive(i)
            and r.guide=="starter_skyborne_zephras_"..r.side:lower().."_1_12" then
            local starter=E:GetGuide(r.guide)
            if starter and starter.steps[r.step] and AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress[r.guide]==r.step then
                record(r,"story",starter,r.step,starter.steps[r.step].questId,"visit."..i)
            end
        end
        if not r.away then record(r,"away",nil,nil,nil,"review");r.away=true end
        return
    end
    if not s or not g.steps[i] or AetherGuideCharDB.activeGuideId~=g.id then return end
    if r.classVisit then
        local t=E.ClassProgression:Trip()
        if t and not r.away and g.id==r.guide and t.quest==r.classVisit and F.session==r then
            -- Wait for ClassProgression:Return to confirm the selection.
            return
        end
        r.classVisit=nil
        record(r,"shift",g,i,s.questId,"review")
    end
    local kind=F.session~=r and "reload" or r.away and "return" or nil
    if kind and r.exited and r.guide~=g.id then
        record(r,kind,g,i,s.questId,"handoff")
    elseif kind and (r.guide~=g.id or r.step~=i) then record(r,"shift",g,i,s.questId,"review") end
    if F.session~=r then F.sync=nil end
    F.session=r;r.away=nil
    cursor(r,g,i,kind)
    if (kind=="return" or kind=="reload") and g.id=="starter_skyborne_zephras_"..r.side:lower().."_1_12" then
        local other=AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress["skyborne_"..r.side:lower().."_journey"]
        if positive(other) then record(r,"story",g,i,s.questId,kind.."."..other) end
    end
end
E:RegisterCallback("STEP_CHANGED",changed)
E:RegisterCallback("CAMPAIGN_CLASS_RETURN",function(g,i,t)
    local r=active()
    if not r or r.classVisit~=t.quest or r.guide~=g.id or not g.steps[i] or r.away then return end
    r.classVisit=nil
    record(r,"class",g,i,t.quest,E:IsQuestDone(t.quest) and "done" or "early")
    if i~=r.step or path(g)~=r.path then record(r,"shift",g,i,g.steps[i].questId,"review") end
    cursor(r,g,i)
end)
-- Normal startup publishes the restored step silently. Combat-deferred
-- chapter loading instead publishes STEP_CHANGED once the data is ready.
E:RegisterCallback("ENGINE_READY",function()
    local r=active()
    if not r or F.session==r or E.reviewGuide or E.JourneyState:IsStopped() then return end
    local g,i,s=focus()
    if s then changed(g,s,i)
    elseif r.classVisit then
        local other,n,chapter=E:GetActiveStep()
        if other then changed(chapter,other,n) end
    end
end)
E:RegisterCallback("CAMPAIGN_TRIP",function(kind) F:Snapshot(kind) end)
E:RegisterCallback("CAMPAIGN_EXIT",function(g)
    local r=active()
    if not r or r.guide~=g.id or r.exited or not positive(r.step) then return end
    saveLast(r,g)
    local s=g.steps[r.step]
    if r.lastStep and g.steps[r.lastStep] then
        record(r,"verified",g,r.lastStep,g.steps[r.lastStep].questId,r.lastState)
    end
    record(r,"exit",g,r.step,s and s.questId,r.lastStep==r.step and "confirmed" or "review")
    r.exited=true
end)
function F:LevelEvent(n)
    local r=active()
    n=E.Plain(n)
    if r and positive(n) and n>1 and n<=60 and r.lastLevel~=n then
        local g,i=focus()
        record(r,"level",g,i,nil,"event",n);r.lastLevel=n
    end
end
function F:HandIn(q)
    local r=active()
    q=E.Plain(q)
    if not r or not match(r,q) then return end
    local g,i=focus()
    observe(r,q,"done",g,i)
end
E:OnGameEvent("QUEST_ACCEPTED","CampaignField",function(_,a,b)
    local r=active()
    if not r then return end
    local q=E.Plain(b) or E.Plain(a)
    if match(r,q) and read(C_QuestLog and C_QuestLog.IsOnQuest,q)==true then
        local g,i=focus()
        observe(r,q,"held",g,i)
    end
end)
local function inspect()
    local r=active()
    if not r then return end
    local g,i=focus()
    scan(r,g,i)
end
E:OnGameEvent("GOSSIP_SHOW","CampaignField",inspect)
E:OnGameEvent("QUEST_LOG_UPDATE","CampaignField",function()
    local r=active()
    if r and (r.check or AetherGuideCharDB.campaignRepair) then inspect() end
end)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA","CampaignField",function()
    local r=active()
    if not r then return end
    local m=read(C_Map and C_Map.GetBestMapForUnit,"player")
    if positive(m) and r.zone~=m then r.zone=m;F:Snapshot("zone") end
end)
E:OnGameEvent("PLAYER_LOGOUT","CampaignField",function() F:CloseSession() end)

function F:Summary(row)
    local r=AetherGuideCharDB and AetherGuideCharDB.campaignField
    if not r then row("Field log off  /  Optional on this character")
    elseif type(r)=="table" and (r.build=="campaign.7" or r.build=="campaign.8" or r.build=="campaign.9" or r.build=="campaign.10" or r.build=="campaign.11" or r.build=="campaign.12" or r.build=="campaign.13" or r.build=="campaign.14" or r.build=="campaign.15" or r.build=="campaign.16" or r.build=="campaign.17" or r.build=="campaign.18" or r.build=="campaign.19" or r.build=="campaign.20" or r.build=="campaign.21") then row("Previous log preserved. Review a copy with the field kit before clearing it.")
    elseif not valid(r) then row("Saved field log needs review. Recording suspended.")
    else
        row(("Field log  /  %s  /  %d of %d observations"):format(
            r.full and "Full" or r.enabled and "Recording" or "Paused",#r.records,self.limit))
        local t=r.progress
        if type(t)=="table" then
            row(("Level events %d / 59  /  Arrivals %d / %d  /  Exits %d / 10"):format(
                t.events,t.arrivals,t.entries,t.exits))
            if type(t.firstGap)=="table" then
                row(("Missing %s at chapter %s / Row %s. Keep this history for review."):format(
                    tostring(t.firstGap.reading),tostring(t.firstGap.kind),tostring(t.firstGap.row)))
            elseif t.gap then row("Continuity needs review. Keep this history for individual checks.") end
            if r.manual then row("Manual advances to review  /  "..r.manual.."  /  Verify the affected objectives.") end
        end
        local done,held,offer,total,flags=0,0,0,0,0
        for q in pairs(sides[r.side]) do
            total=total+1
            local v=r.states[q]
            if r.handed[q] then done=done+1
            elseif v=="flagged" then flags=flags+1
            elseif v=="held" or v=="ready" then held=held+1
            elseif v=="offered" then offer=offer+1 end
        end
        row(("%d checks for this faction  /  %d hand-ins, %d held, %d offers only"):format(total,done,held,offer))
        row(("Prior completion flags  /  %d  /  Hand-ins count after visiting the check."):format(flags))
    end
    row("Alpha needs separate live Alliance and Horde reviews.")
end
local function safe()
    return AetherGuideCharDB and not E.saveBlocked and not E.FoundationRecovery.closed
        and not (InCombatLockdown and InCombatLockdown())
end
function F:Command(rest)
    local word=tostring(rest or ""):lower():match("^%s*(.-)%s*$")
    if word~="field" and not word:match("^field%s") then return false end
    if not safe() then E:Print(E.L["Review your field log outside combat."]);return true end
    local r=AetherGuideCharDB.campaignField
    if word=="field start" then
        local ok,reason=self:Start()
        if not ok then E:Print(reason or "Choose a campaign step with no existing field log.") end
    elseif word=="field mark" and not self:Snapshot("mark") then E:Print(E.L["Start or resume the field log first."])
    elseif word=="field pause" and active() then self:Toggle()
    elseif word=="field resume" and valid(r) and not r.enabled then self:Toggle()
    elseif word=="field clear confirm" and r and not active() then
        AetherGuideCharDB.campaignField=nil;self.session=nil
    end
    E.CampaignJourney:Open("field")
    return true
end
E.ActivityPages.field=function(_,rows,open)
    if E.ConnectedTrip then return E.ActivityPages.trip(nil,rows,open) end
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    if not safe() then row("Review outside combat.");return end
    local c=AetherGuideCharDB
    local r=c.campaignField
    F:Summary(row)
    row("Local to this character. Records levels, profile type, maps, class, race, steps, XP, quest states and giver IDs.")
    local g,i=focus()
    local function action(fn)
        return function()
            if not safe() or c~=AetherGuideCharDB or r~=c.campaignField then return end
            local now,j=focus()
            if g==now and i==j then fn() end
            open("field")
        end
    end
    if not r then
        if g and g.steps[i] then
            row("Start recording this character",action(function() F:Start() end))
            row("Begin at level 1 in a starter chapter for a continuous history. Later starts are useful for diagnosis.")
        else row("Choose a campaign step first.") end
    elseif valid(r) then
        if not r.full then
            local enabled=r.enabled
            row(enabled and "Pause recording" or "Resume recording",action(function()
                if r.enabled==enabled then F:Toggle() end
            end))
            if enabled then row("Record current position",action(function() F:Snapshot("mark") end)) end
        end
        if g and not E.CampaignAudit:Hidden() then
            local ids={}
            for n in pairs(cases[g.id] or {}) do ids[#ids+1]=n end
            table.sort(ids)
            for _,n in ipairs(ids) do
                local q=cases[g.id][n]
                row(("Step %d  /  #%d  /  %s"):format(n,q,tag(r.states[q])~="-" and r.states[q] or "No personal evidence"))
            end
        end
        row("Quest observations never change credit. Save a copy after logout before starting a new history.")
    end
    if r and not active() then row("Erase this character's paused log only  /  /ag journey field clear confirm") end
    if E.CampaignPlaytest then row("First playable review",function() open("playtest") end) end
    row("Refresh field log",function() open("field") end)
    row("Back to Journey",function() open("journey") end)
end
