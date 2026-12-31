-- On-demand Journey view. Keep the full catalog, selected route and
-- character-specific hand-ins separate. Only the explicit Track action navigates.
local E=AetherGuide
local A=E.CampaignAudit
local Z={size=12}
E.CampaignZones=Z
local function blocked()
    return E.saveBlocked or not AetherGuideCharDB or E.FoundationRecovery.closed or E.publishingStep
        or E.reviewGuide or (InCombatLockdown and InCombatLockdown())
end
local function add(z,g,n,s,kind)
    local q=s.questId
    if not q then return end
    local v=z.byId[q]
    if not v then
        v={q=q,refs={},opens={},state=A:Evidence(q)}
        z.byId[q]=v;z.list[#z.list+1]=v
    end
    if not v[kind] then
        v[kind]=true
        z[kind]=z[kind]+1
        if kind=="explorer" and v.route then z.shared=z.shared+1 end
    end
    local ref={guide=g,index=n,step=s,kind=kind}
    v.refs[#v.refs+1]=ref
    if kind=="route" and E:IsStepSkipped(g.id,n) then v.skipped=true end
    if s.zoneMapId==z.map then v.localStep=true end
    if s.action=="ACCEPT" then
        if kind=="route" and s.zoneMapId==z.map then
            v.routePickup=true
            if E:IsStepApplicable(s) then v.routeApplies=true end
        end
        if s.zoneMapId==z.map then v.localPickup=true end
        if not E:IsStepApplicable(s) then
            if s.rep or s.profession then v.conditional=true end
            return
        end
        if s.zoneMapId~=z.map then return end
        local closed,held
        for _,other in ipairs(s.excl or {}) do
            local status=A:Evidence(other)
            if status=="done" then closed=other
            elseif status=="verify" then v.conditional=true
            elseif status~="open" then held=other end
        end
        if closed then v.excluded=closed end
        if not closed and (not v.pick or (s.item and not v.pick.step.item)) then v.pick=ref;v.conflict=held end
    elseif E:IsStepApplicable(s) then
        if s.action=="TURNIN" and not v.finish then v.finish=ref end
        if s.action=="COMPLETE" and not v.objective and v.state=="held"
            and not E.StepChecks.IsStepComplete(s,n,g) then v.objective=ref end
    end
end
local function classify(z,v)
    local state=v.state
    local pick=v.pick
    if not pick or (v.routePickup and not v.routeApplies) then
        if v.excluded then return "unavailable","Excluded by hand-in #"..v.excluded end
        if not v.localPickup then return "verify","Pickup outside this zone or unrecorded" end
        if v.conditional then return "verify","Check profession or reputation" end
        return "unavailable","Different class, race, faction or path"
    end
    if state=="done" then return "done","Hand-in confirmed" end
    if state=="verify" then return "verify","Check quest log" end
    if state=="failed" then return "open","Review failed quest" end
    if v.conditional and v.pick then return "verify","Check the alternative requirements" end
    if state=="ready" then v.target=v.finish;return "open","Ready to hand in" end
    if state=="held" then v.target=v.objective;return "open","In your log" end
    if v.conflict then return "verify","Conflicting quest in your log" end
    if A:Conflict(v.q,z.g.faction) then return "verify","Verify faction with giver" end
    local s=pick.step
    if s.minLevel and s.minLevel>z.level then return "open","Reach level "..s.minLevel end
    local missing,have={},0
    for _,q in ipairs(s.pre or {}) do
        local status=A:Evidence(q)
        if status=="done" then have=have+1 else missing[#missing+1]=q end
    end
    local need=s.preNeed or #(s.pre or {})
    if have<need then
        v.missing=missing
        return "open","Need "..(need-have).." hand-in(s) from "..table.concat(missing,", ")
    end
    if v.skipped then return "open","Skipped on the route" end
    v.target=pick
    if E.ItemStarts then v.source=E.ItemStarts:Source(s) end
    if v.source and v.source.inBags then return "open","Use the quest item in your bags" end
    return "open",v.source and v.source.label or "Check pickup"
end
local function rank(v,p)
    if v.status~="open" then return v.status=="verify" and 8 or v.status=="unavailable" and 9 or 10 end
    if v.state=="failed" then return 0 end
    if v.source and v.source.inBags then return 1 end
    if v.state=="ready" then return 2 end
    if v.state=="held" then return 3 end
    if not v.target then return 7 end
    if #v.opens>0 or (p.pace=="thorough" and not v.route) then return 4 end
    if (p.pace=="explore" and v.secret) or v.route then return 5 end
    return 6
end
function Z:Build(g,map,extra,secrets)
    local z={g=g,map=map,level=UnitLevel("player") or 0,byId={},list={},route=0,explorer=0,shared=0,
        secret=0,done=0,open=0,verify=0,unavailable=0,scope=extra and extra.id,profile=E.LevelingProfiles:Current()}
    local here={}
    for _,s in ipairs(g.steps) do if s.zoneMapId==map and s.questId then here[s.questId]=true end end
    local home=E.CampaignJourney:IsStarter(g) and g.steps[1].zoneMapId==map
    for n,s in ipairs(g.steps) do
        if home or here[s.questId] then add(z,g,n,s,"route") end
    end
    if extra and (extra.faction==g.faction or extra.faction=="Both") then
        for n,s in ipairs(extra.steps) do add(z,extra,n,s,"explorer") end
    else z.scope=nil end
    for _,guide in ipairs(secrets or {}) do
        if guide.faction==g.faction or guide.faction=="Both" then
            for n,s in ipairs(guide.steps) do if s.zoneMapId==map then add(z,guide,n,s,"secret") end end
        end
    end
    for _,v in ipairs(z.list) do
        v.status,v.reason=classify(z,v)
        z[v.status]=z[v.status]+1
        if v.pick then
            for _,id in ipairs(v.pick.step.pre or {}) do
                local root=z.byId[id]
                if root then root.opens[#root.opens+1]=v.q end
            end
        end
        v.cross=v.finish and v.finish.step.zoneMapId and v.finish.step.zoneMapId~=map
    end
    table.sort(z.list,function(a,b)
        local x,y=rank(a,z.profile),rank(b,z.profile)
        return x<y or (x==y and a.q<b.q)
    end)
    return z
end
local function sourceFor(g,map)
    local extra=E.ZoneRoute and E.ZoneRoute.ExplorerGuide(map)
    local secrets={}
    for id,t in pairs(E:GetAllGuides()) do
        if t.pack=="explorer" and (id:match("^secret_") or id:find("secrets_",1,true)) then secrets[#secrets+1]=t end
    end
    table.sort(secrets,function(a,b) return a.id<b.id end)
    return Z:Build(g,map,extra,secrets)
end
local function scopeKey(g,map)
    return table.concat({g.id,map,E.Branches:PathKey(g)},"/")
end
local function remember(z)
    local c=AetherGuideCharDB
    local key=scopeKey(z.g,z.map)
    local prior=c.campaignZoneScope
    if not z.scope then
        if prior and prior.key==key then z.prior=prior end
        return
    end
    if not time or not date then return end
    local stamp=date("%Y-%m-%d",time())
    c.campaignZoneScope={key=key,stamp=stamp,done=z.done,eligible=z.done+z.open,build=E.PRODUCT_VERSION or "11"}
end
local function details(v)
    if A:Hidden() and (v.state=="open" or v.state=="verify") then return "Undiscovered quest" end
    return (E.QuestTitle and E:QuestTitle(v.q)) or ("Quest #"..v.q)
end
local function sourceAllowed(g,i,q)
    local b=E.CampaignIntelligence:Block(g,i)
    if b then return b.code=="unknown" and b.quest==q end
    return g.steps[i].questId~=q
end
local function canTravel(z,v)
    local c=AetherGuideCharDB
    local s,i,g=E:GetActiveStep()
    if blocked() or not s or not z.scope or not v or not v.target or v.status~="open" or v.skipped
        or not z.profile.optional or E:IsHardcoreProfile() or E:IsPaused() or E.CampaignJourney.pending
        or c.campaignRepair or E.ClassProgression:Trip() or E.JourneyState:IsOnHold()
        or z.g~=g or s~=g.steps[i] or not sourceAllowed(g,i,v.q) then return false end
    local t=v.target.step
    if (v.source and v.source.inBags) or v.state=="failed" or t.protected or t.escort or t.timed
        or t.dungeon or t.elite or t.warn or t.risk or t.gameWaypoint or t.indoor or t.floor or t.transport then return false end
    if A:Hidden() and v.state=="open" then return false end
    if E.CampaignIntelligence:Block(v.target.guide,v.target.index) then return false end
    return E:GetStepPoint(t)~=nil
end
function Z:Preview(z,v)
    if not canTravel(z,v) then return end
    local t=v.target
    local c=AetherGuideCharDB
    local i=c.stepIndex
    return {c=c,g=z.g,i=i,q=v.q,map=z.map,key=table.concat({scopeKey(z.g,z.map),i,c.guideProgress[z.g.id] or i,
        E:StableStepIdentity(z.g.steps[i]),E.JourneyState.revision,z.profile.name,z.level,t.guide.id,t.index,
        E:StableStepIdentity(t.step),v.state,tostring(v.cross)},"|")}
end
function Z:Track(p)
    if not p or blocked() or p.c~=AetherGuideCharDB or E:GetActiveGuide()~=p.g then return false end
    local z=sourceFor(p.g,p.map)
    local v=z.byId[p.q]
    local fresh=self:Preview(z,v)
    if not fresh or p.key~=fresh.key or fresh.q~=p.q then return false end
    local t=v.target
    local map,x,y=E:GetStepPoint(t.step)
    local c=p.c
    c.campaignRepair={guide=p.g.id,step=fresh.i,anchor=c.guideProgress[p.g.id] or fresh.i,
        identity=E:StableStepIdentity(p.g.steps[fresh.i]),branch=E.Branches:PathKey(p.g),profile=z.profile.name,
        quest=v.q,action=t.step.action,index=t.index,targetIdentity=E:StableStepIdentity(t.step),
        zoneGuide=t.guide.id,zoneMap=z.map,map=map,x=x,y=y,text=t.step.note or t.step.action}
    E.CampaignRecovery:RefreshTarget()
    return true
end

-- Read only loaded records while navigating. A missing Explorer pack after
-- reload must leave the campaign return action accessible.
function Z:State(r,g,i)
    local guide=E:GetGuide(r.zoneGuide)
    local t=guide and guide.steps[r.index]
    local state=A:Evidence(r.quest)
    if g.steps[i].questId and E:IsQuestDone(g.steps[i].questId) then return "done","Campaign hand-in confirmed. Resume leveling." end
    if state=="done" or (r.action=="ACCEPT" and (state=="held" or state=="ready")) or
        (r.action=="COMPLETE" and state=="ready") then return "done","Zone objective confirmed. Resume leveling." end
    if not t or t.questId~=r.quest or t.action~=r.action or E:StableStepIdentity(t)~=r.targetIdentity
        or not E:IsStepApplicable(t) or E:IsStepSkipped(guide.id,r.index) or E:IsHardcoreProfile()
        or not sourceAllowed(g,i,r.quest) or E.CampaignIntelligence:Block(guide,r.index)
        or (r.action=="TURNIN" and state~="ready") or (r.action=="COMPLETE" and state~="held")
        or state=="verify" or state=="failed" then
        return "review","Check the log or reopen zone data. Your campaign is still saved."
    end
    if t==g.steps[i] or (guide~=g and guide.pack~="explorer") then return "review","Check the selected guide." end
    local map,x,y=E:GetStepPoint(t)
    if not map or r.map~=map or math.abs(x-r.x)>0.00001 or math.abs(y-r.y)>0.00001 then
        return "review","The location changed. Check the current guide before travelling."
    end
    if state=="open" and A:Hidden() then return "review","Optional lead hidden. Resume leveling." end
    if t.item and E.ItemStarts then
        local item=E.ItemStarts:Source(t)
        if item and item.inBags then return "bags",item.hint end
    end
    if r.action=="COMPLETE" and E.StepChecks.IsStepComplete(t,r.index,guide) then return "done","Objective confirmed. Resume leveling." end
    return "active",t.note or t.action
end
-- Explicit request only. A missing local pickup can belong to an earlier
-- zone outside the current chapter, e.g. the report turned in at Westfall.
function Z:Locate(g,i,q)
    if blocked() or A:Hidden() or not E.ZoneRoute then return end
    local s,current,guide=E:GetActiveStep()
    if guide~=g or current~=i or not s or not sourceAllowed(g,i,q) then return end
    if E.LoadAdaptivePack then E:LoadAdaptivePack("AetherGuide_Explorer") end
    local matches={}
    for id,t in pairs(E:GetAllGuides()) do
        if t.pack=="explorer" and id:match("^complete_") and (t.faction==g.faction or t.faction=="Both") then
            for _,step in ipairs(t.steps) do
                if step.questId==q and step.action=="ACCEPT" and E:IsStepApplicable(step)
                    and E.ZoneRoute.ExplorerGuide(step.zoneMapId)==t then
                    matches[step.zoneMapId]=true
                end
            end
        end
    end
    local map=next(matches)
    if map and not next(matches,map) then return self:Open(map,q) end
    E:Print(E.L["No single eligible pickup in the bundled zone lists. Check your log and the quest giver."])
end
function Z:Open(map,q)
    if blocked() then return end
    local s,i,g=E:GetActiveStep()
    if not g or not E.CampaignJourney:Managed(g) then E:Print(E.L["Choose a starter or campaign chapter first."]);return end
    if AetherGuideCharDB.campaignRepair then return E.CampaignJourney:Open() end
    map=map or (C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))) or (s or g.steps[#g.steps]).zoneMapId
    if type(map)~="number" or map<=0 or map%1~=0 then E:Print(E.L["Choose a known map ID."]);return end
    if E.LoadAdaptivePack then E:LoadAdaptivePack("AetherGuide_Explorer") end
    self.map,self.tab,self.page,self.focus,self.guide=map,"character",1,q,g
    E.CampaignJourney:Open("zoneQuests")
end
E:RegisterCallback("STEP_CHANGED",function()
    if Z.guide and Z.guide~=E:GetActiveGuide() then Z.guide,Z.focus=nil,nil end
end)
function Z:Command(rest)
    local cmd,arg=tostring(rest or ""):lower():match("^%s*(%S+)%s*(.-)%s*$")
    if cmd=="audit" then E.CampaignJourney:Open("audit");return true end
    if cmd~="zone" then return false end
    if arg~="" and not arg:match("^%d+$") then E:Print(E.L["Use /ag journey zone or /ag journey zone 1429."]);return true end
    self:Open(tonumber(arg))
    return true
end

local function focus(row,z,v,go)
    local hidden=A:Hidden() and (v.state=="open" or v.state=="verify")
    row(details(v).."  /  "..v.status)
    row("Sources  /  "..(v.route and "Route  " or "")..(v.explorer and "Explorer  " or "")..(v.secret and "Hidden lead" or ""))
    local warned={}
    for _,t in ipairs(v.refs) do
        local warn=t.step.warn
        if warn and not warned[warn] then
            row(hidden and "Warning  /  Check hazards and group requirements." or "Warning  /  "..tostring(warn))
            warned[warn]=true
        end
    end
    if hidden then row("Details hidden by spoiler preferences.");return end
    row(v.reason)
    if v.cross then row("Cross-zone hand-in  /  Map "..v.finish.step.zoneMapId..". Check travel before leaving.") end
    if v.source and v.source.inBags then row(v.source.hint)
    elseif v.target then row(v.target.step.note or v.target.step.action)
    elseif v.pick and v.status=="open" then row(v.pick.step.note or "Check the quest log.") end
    local p=Z:Preview(z,v)
    if p then
        row("Optional stop  /  Return to "..z.g.title.." at step "..p.i)
        row("Track this objective",function()
            if not Z:Track(p) then E:Print(E.L["The objective changed. Check your zone and quest log again."]) end
            go("journey")
        end)
    end
    for _,q in ipairs(v.missing or {}) do
        local id=q
        if z.byId[q] then row("Review prerequisite  /  "..details(z.byId[q]),function() go(nil,id) end) end
    end
    for _,q in ipairs(v.opens) do
        local id=q
        row("Follow-up  /  "..details(z.byId[q]),function() go(nil,id) end)
    end
end
E.ActivityPages.zoneQuests=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local function go(page,q)
        Z.focus=q
        open(page or "zoneQuests")
    end
    local g=E:GetActiveGuide()
    if blocked() or not g or g~=Z.guide then
        row("Reopen the zone from your current chapter outside combat.")
        row("Return to Journey",function() go("journey") end)
        return
    end
    local z=sourceFor(g,Z.map)
    remember(z)
    row("Map "..Z.map.."  /  "..g.title.."  /  Saved step "..AetherGuideCharDB.stepIndex)
    if z.scope then
        row(("Eligible hand-ins  /  %d of %d  /  %d unavailable  /  %d to verify"):format(z.done,z.done+z.open,z.unavailable,z.verify))
        row(("Route %d  /  Explorer %d  /  Shared %d  /  Combined %d"):format(z.route,z.explorer,z.shared,z.route+z.explorer-z.shared))
    elseif z.prior then
        row(("Explorer unavailable. Last review %s  /  %d of %d."):format(z.prior.stamp,z.prior.done,z.prior.eligible))
    else row("Coverage unknown. No matching Explorer list is available.") end
    if Z.focus and z.byId[Z.focus] then
        focus(row,z,z.byId[Z.focus],go)
        row("Back to list",function() go() end)
    else
        local tabs={{"route","Route"},{"character","Character"},{"catalog","Catalog"}}
        for _,pair in ipairs(tabs) do
            local id=pair[1]
            row((Z.tab==id and "> " or "")..pair[2],function() Z.tab=id;Z.page=1;go() end)
        end
        local list={}
        for _,v in ipairs(z.list) do
            if Z.tab=="catalog" or (Z.tab=="route" and v.route) or
                (Z.tab=="character" and (v.status=="open" or v.status=="done")) then list[#list+1]=v end
        end
        if Z.tab=="route" then table.sort(list,function(a,b) return a.refs[1].index<b.refs[1].index end) end
        local pages=math.max(1,math.ceil(#list/Z.size))
        Z.page=math.max(1,math.min(Z.page,pages))
        row(("%d distinct quests  /  Page %d of %d"):format(#list,Z.page,pages))
        for j=(Z.page-1)*Z.size+1,math.min(#list,Z.page*Z.size) do
            local v=list[j]
            local title=details(v)
            local reason=title=="Undiscovered quest" and v.status or v.reason
            row(title.."  /  "..reason,function() go(nil,v.q) end)
        end
        if Z.page>1 then row("Previous page",function() Z.page=Z.page-1;go() end) end
        if Z.page<pages then row("Next page",function() Z.page=Z.page+1;go() end) end
        row("Refresh zone",function() Z:Open(z.map) end)
    end
    row("Return to Journey",function() go("journey") end)
end
