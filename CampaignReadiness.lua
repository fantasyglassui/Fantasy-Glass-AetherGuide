-- Campaign 6. Read-only chapter and material review. This is deliberately
-- separate from project achievement progress and historical bank snapshots.
local E=AetherGuide
local R={epoch=0}
E.CampaignReadiness=R
local function busy()
    return E.saveBlocked or E.FoundationRecovery.closed or E.publishingStep or not AetherGuideCharDB
        or (InCombatLockdown and InCombatLockdown())
end
local function count(v)
    return type(v)=="number" and v>=0 and v%1==0 and v<1000000000
end
local function carried(id)
    local f=C_Item and C_Item.GetItemCount or GetItemCount
    if not f then return end
    local ok,n=pcall(f,id,false,false,false)
    if ok then
        n=E.Plain(n)
        if count(n) then return n end
    end
end
R.Carried=carried
function R:Supply(owned)
    if busy() or E.reviewGuide or (E:IsPaused() and not (owned and owned==AetherGuideCharDB.connectedTrip)) or E.CampaignJourney.pending or E.JourneyState:IsOnHold() then return end
    local c=AetherGuideCharDB
    local store=c.craftProjects
    if type(store)~="table" or type(store.list)~="table" or c.campaignRepair or E.ClassProgression:Trip() then return end
    local project=store.list[tonumber(store.current)]
    if not project then
        for _,v in ipairs(store.list) do
            if type(v)=="table" and not v.done then project=v;break end
        end
    end
    local s,i,g=E:GetActiveStep()
    if not s or not g or s~=g.steps[i] or not E.CampaignJourney:Managed(g) or not E.JourneyState:CheckResume(g)
        or type(project)~="table" or project.done or type(project.items)~="table" then return end
    local lines,seen={},{}
    local profile=E.LevelingProfiles:Current()
    local parts={self.epoch,E.JourneyState.revision,g.id,i,E:StableStepIdentity(s),E.Branches:PathKey(g),
        profile.name,tostring(store.current),tostring(project.name)}
    local shortage=0
    local claims=E.ConnectedTrip and E.ConnectedTrip:Claims(nil,project)
    for _,it in ipairs(project.items) do
        if type(it)~="table" or not count(it.id) or it.id<1 or not count(it.count) or it.count<1 then return end
        if seen[it.id] then return end
        seen[it.id]=true
        local n=carried(it.id)
        local locks=c.craftReserves
        if locks~=nil and type(locks)~="table" then return end
        local locked=locks and (locks[it.id] or locks[tostring(it.id)]) or 0
        if not n or not count(locked) then return end
        local ready=math.max(0,n-locked)
        if E.ConnectedTrip then
            ready=E.ConnectedTrip:ProjectReady(claims,project,it.id,ready)
            parts[#parts+1]="available/"..ready
        end
        local missing=math.max(0,it.count-ready)
        shortage=shortage+missing
        lines[#lines+1]={id=it.id,need=it.count,carried=n,locked=locked,ready=ready,missing=missing}
        parts[#parts+1]=table.concat({it.id,it.count,n,locked},"/")
    end
    if #lines==0 then return end
    return {c=c,g=g,i=i,project=project,lines=lines,missing=shortage,key=table.concat(parts,"|")}
end
function R:Review(p)
    if not p or p~=self.offer then return false end
    local fresh=self:Supply()
    self.offer=nil
    if not fresh or p.c~=fresh.c or p.g~=fresh.g or p.project~=fresh.project or p.key~=fresh.key
        or fresh.missing==0 then return false end
    E.CampaignJourney:Open("supplies")
    return true
end
function R:Invalidate()
    self.epoch=self.epoch+1
    self.offer=nil
end
local function invalidate() R:Invalidate() end
E:RegisterCallback("STEP_CHANGED",invalidate)
E:RegisterCallback("CRAFT_PROJECTS_CHANGED",invalidate)
E:OnGameEvent("BAG_UPDATE_DELAYED","CampaignReadiness",invalidate)
E:OnGameEvent("PLAYER_LOGOUT","CampaignReadiness",invalidate)
local function line(rows,text,fn) rows[#rows+1]={text=text,onClick=fn} end
E.ActivityPages.supplies=function(_,rows,open)
    local p=R:Supply()
    if p then
        line(rows,tostring(p.project.name).."  /  Saved step "..p.i)
        line(rows,"Current bags less reserves and earlier project claims. Bank and alt stock are excluded.")
        for _,v in ipairs(p.lines) do
            local name=E.Workshop and E.Workshop.Name and E.Workshop.Name(v.id) or ("Item #"..v.id)
            line(rows,("%s  /  %d required, %d missing"):format(name,v.need,v.missing))
            line(rows,("%d carried, %d reserved, %d ready"):format(v.carried,v.locked,v.ready))
        end
        if p.missing>0 and E.ConnectedTrip then line(rows,"Plan a gathering trip",function() open("trip") end) end
        if p.missing==0 then line(rows,"No shortage remains.") end
    else line(rows,"Check the selected project and your bags.") end
    line(rows,"Return to Journey",function() open("journey") end)
end
E.ActivityPages.readiness=function(_,rows,open)
    local function row(text,fn) line(rows,text,fn) end
    if busy() then row("Review outside combat after your character has loaded.");return end
    local c=AetherGuideCharDB
    local s,i,g=E:GetActiveStep()
    if not g or not E.CampaignJourney:Managed(g) then
        row("Select a starter or campaign chapter to review.")
    else
        row(g.title.."  /  "..E.LevelingProfiles:Current().name)
        row("Current step "..i.."  /  "..#g.steps.." authored steps")
        if E.JourneyState:IsStopped() then row("Stopped. No automatic resume.")
        elseif E.reviewGuide or not E.JourneyState:CheckResume(g) then row("Review the saved position before moving on.")
        elseif not c.journeyCheckpoint then row("No recorded checkpoint. Check the selected guide.")
        else row("Checkpoint matches the selected path.") end
        if c.campaignRepair then
            local state,text=E.CampaignRecovery:State(c.campaignRepair,g,i)
            row("Return step "..c.campaignRepair.step.."  /  "..state)
            row(text)
        elseif s and s.questId then
            local hint=E.CampaignSources and E.CampaignSources:Hint(g,s)
            if hint then row(hint) end
            local b=E.CampaignIntelligence:Block(g,i)
            if b then row(b.text,function() E.CampaignChains:Open() end)
            else row("Current quest  /  "..E.CampaignAudit:Evidence(s.questId)) end
        end
        row("Next chapter  /  "..(g.nextGuideId or "Choose your level 60 goal"))
        row("Review chapter and eligibility",function() open("audit") end)
        local p=R:Supply()
        R.offer=p and p.missing>0 and p or nil
        if R.offer then
            row("Review project shortage  /  "..p.missing.." missing",function()
                if not R:Review(p) then E:Print(E.L["Requirements changed. Check your project again."]);open("readiness") end
            end)
        elseif p then row("Selected project  /  No direct item shortage") end
    end
    if E.CampaignField and not E.ConnectedTrip then E.CampaignField:Summary(row) end
    row("Back to Journey",function() open("journey") end)
end
