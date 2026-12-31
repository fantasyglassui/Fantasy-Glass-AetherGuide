-- One character preference, independent of the authored guide and branch.
local E=AetherGuide
local P={order={"Balanced","Speed","Adventure","Completionist","Hardcore","Duo","Hardcore Duo"}}
E.LevelingProfiles=P
local defaults={
    Balanced={"standard","campaign","Keep the authored route and group compatible tasks."},
    Speed={"quick","speed","Prefer shorter verified walks and quick hand-ins."},
    Adventure={"explore","campaign","Favor local stories and exploration in the suggestion slot."},
    Completionist={"thorough","campaign","Review missing chains and one-way choices before leaving."},
    Hardcore={"careful","hardcore","Keep strict order and avoid speculative shortcuts and skips."},
    Duo={"shared","duo","Look for a shared task. Only your own log advances your route."},
    ["Hardcore Duo"]={"careful","hardcoreduo","Keep strict order. Check both players before a shared action."},
}
local pace={standard=true,quick=true,explore=true,thorough=true,careful=true,shared=true}
local detail={standard=true,brief=true,detailed=true}
local function clean(s)
    return (tostring(s or ""):match("^%s*(.-)%s*$"))
end
local function builtin(name)
    for _,label in ipairs(P.order) do if label:lower()==clean(name):lower() then return label end end
end
local function validName(s)
    return type(s)=="string" and #s>0 and #s<=32 and s:match("^[%w][%w _%-]*$") and clean(s)==s and not builtin(s)
end
local function validCopy(v)
    return type(v)=="table" and defaults[v.base] and pace[v.pace] and detail[v.detail]
        and type(v.optional)=="boolean"
end
function P:Valid(t)
    if t==nil then return true end
    if type(t)~="table" or type(t.copies)~="table" or type(t.active)~="string" then return false end
    local n,used=0,{}
    for k,v in pairs(t.copies) do
        n=n+1
        if n>20 or not validName(k) or used[k:lower()] or not validCopy(v) then return false end
        used[k:lower()]=true
    end
    return defaults[t.active]~=nil or t.copies[t.active]~=nil
end
local function policy(name,copy)
    local base=copy and copy.base or name
    local def=defaults[base]
    if not def then return end
    local hc=base=="Hardcore" or base=="Hardcore Duo"
    return {name=name,base=base,hardcore=hc,duo=base=="Duo" or base=="Hardcore Duo",
        pace=hc and "careful" or (copy and copy.pace or def[1]),family=def[2],
        detail=copy and copy.detail or "standard",optional=not copy or copy.optional,summary=def[3]}
end
local function saved()
    local c=AetherGuideCharDB
    return type(c)=="table" and not E.saveBlocked and c.levelingPlan or nil
end
function P:Find(name)
    local label=builtin(name)
    if label then return policy(label) end
    local t=saved()
    if t then
        for k,v in pairs(t.copies) do
            if k:lower()==clean(name):lower() then return policy(k,v) end
        end
    end
end
function P:Current()
    local t=saved()
    if not t then return policy("Balanced") end
    return policy(t.active,t.copies[t.active])
end
function P:Hardcore()
    local t=saved()
    local id=t and t.active
    local base=id and (defaults[id] and id or t.copies[id].base)
    return base=="Hardcore" or base=="Hardcore Duo"
end
function P:Custom(name,base,mode,hints,offers)
    local parent=self:Find(base)
    if not parent or not validName(name) or self:Find(name) then return end
    local copy={base=parent.base,pace=mode,detail=hints,optional=offers}
    if not validCopy(copy) then return end
    return policy(name,copy)
end
local function inCombat() return InCombatLockdown and InCombatLockdown() end
local function path(g) return g and E.Branches and E.Branches:PathKey(g) or "" end
function P:Match(g,p)
    if not g then return "Select a chapter to check family coverage." end
    local id=E.CampaignJourney:IsStarter(g) and g.nextGuideId or g.id
    if not id then return "No onward chapter." end
    local c=E.CampaignCatalog
    if p.family=="campaign" then return "Standard chapter retained." end
    local suffix=id:match("^campaign_(.+)$")
    local variant=suffix and p.family.."_"..suffix
    if variant and c and c.byId and c.byId[variant]==p.family then
        return "Matching family in Guides  /  "..E:CampaignFamilyName(p.family)..". Switching guides is a separate choice."
    end
    return "No matching family confirmed. Keep "..id.." and the current branch."
end

local function label(s)
    return s and ((s.questId and "#"..s.questId.."  " or "")..(s.note or s.action)) or "No remaining task"
end
local function forecast(g,i,p)
    local out,keys={},{}
    if g and i and g.steps[i] then
        local list=E.CampaignIntelligence:Forecast(g,i,p)
        for _,n in ipairs(list) do
            local s=g.steps[n]
            local safety=E.ConnectedTrip and E.ConnectedTrip.safety
            local hold=safety and safety.Escort and safety:Escort(s,p)
            out[#out+1]=n.."  "..(hold and ("Hold  /  "..hold) or label(s))
            keys[#keys+1]=n.."="..E:StableStepIdentity(s).."/"..(hold or "")
        end
    end
    return out,table.concat(keys,"/")
end
-- A displayed comparison is tied to the party and plan the player saw.
-- Never carry a downgrade confirmation across a disconnect or new invitation.
local partyRevision=0
function P:PartyRevision() return partyRevision end
local function partyChanged()
    partyRevision=partyRevision+1
    P.review=nil
end
E:OnGameEvent("GROUP_ROSTER_UPDATE","LevelingProfiles",partyChanged)
E:OnGameEvent("UNIT_CONNECTION","LevelingProfiles",function(_,unit)
    if not unit or unit=="party1" or unit=="player" then partyChanged() end
end)
E:RegisterCallback("TRIP_PARTNER_CHANGED",partyChanged)
E:RegisterCallback("TRIP_RUN_CHANGED",partyChanged)
local function fingerprint(p)
    return table.concat({p.name,p.base,p.pace,p.detail,tostring(p.optional)},"/")
end
function P:Preview(p)
    if type(p)=="string" then p=self:Find(p) end
    local c=AetherGuideCharDB
    if not p or not c or E.saveBlocked then return end
    local old=self:Current()
    local s,i,g=E:GetActiveStep()
    if not g and not c.activeGuideId and not E.JourneyState:IsStopped() then
        local start=E.CampaignJourney:Preview()
        if start then g,i,s=start.guide,start.index,start.step end
    end
    local before,a=forecast(g,i,old)
    local after,b=forecast(g,i,p)
    local id=c.activeGuideId or ""
    local key=table.concat({fingerprint(old),fingerprint(p),id,g and g.id or "",i or 0,c.stepIndex or 0,path(g),
        E.JourneyState.revision,partyRevision,a,b,tostring(UnitLevel and UnitLevel("player"))},"|")
    return {character=c,key=key,guide=g,profile=p,old=old,before=before,after=after,
        branch=path(g),coverage=self:Match(g,p),
        rejoin=g and i and ((g.shortTitle or g.title).." / "..i.."  "..label(s)) or "Current saved position"}
end
function P:Apply(preview)
    local trip=E.ConnectedTrip
    if trip and trip:RunHeld() then return false,"run" end
    if (AetherGuideCharDB and (AetherGuideCharDB.campaignRepair or AetherGuideCharDB.connectedTrip)) or (E.ClassProgression and E.ClassProgression:Trip()) or not preview or inCombat() or E.saveBlocked or E.publishingStep or E.FoundationRecovery.closed
        or preview.character~=AetherGuideCharDB or E.CampaignJourney.pending then return false,"review" end
    local p=preview.profile
    local candidate=self:Find(p.name) or self:Custom(p.name,p.base,p.pace,p.detail,p.optional)
    local check=candidate and self:Preview(candidate)
    if not check or check.key~=preview.key then return false,"changed" end
    local copies={}
    for k,v in pairs((saved() or {}).copies or {}) do copies[k]=v end
    if not defaults[p.name] then
        copies[p.name]={base=candidate.base,pace=candidate.pace,detail=candidate.detail,optional=candidate.optional}
    end
    local nextPlan={active=candidate.name,copies=copies}
    if not self:Valid(nextPlan) then return false,"invalid" end
    if trip and trip.partner and trip.partner.session then trip.partner:Revoke() end
    AetherGuideCharDB.levelingPlan=nextPlan
    if trip and trip.safety then trip.safety:Clear() end
    if E.GuideOptimization then E.GuideOptimization.active=nil end
    if E.AdventureDirector then E.AdventureDirector:Forget() end
    if AetherGuideCharDB.activeGuideId then E:SetWaypoint((E:GetActiveStep())) end
    self.review=nil
    E:FireEvent("LEVELING_PROFILE_CHANGED",candidate.name)
    return true
end

E.ActivityPages=E.ActivityPages or {}
E.ActivityPages.profiles=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local function choose(name)
        return function()
            P.review=P:Preview(name)
            open("profiles")
        end
    end
    local r=P.review
    if r and r.character==AetherGuideCharDB then
        local p=r.profile
        row(r.old.name.."  >  "..p.name)
        row(p.summary)
        row("Based on "..p.base.."  /  "..p.pace.."  /  "..p.detail.." hints  /  suggestions "..(p.optional and "on" or "off"))
        row(r.coverage)
        row("Branch retained  /  "..(r.branch~="" and r.branch or "No branch selected"))
        row("Rejoin  /  "..r.rejoin)
        for n=1,math.max(#r.before,#r.after) do
            row("Now  /  "..(r.before[n] or "Check next chapter"))
            row("Proposed  /  "..(r.after[n] or "Check next chapter"))
        end
        if r.old.hardcore and not p.hardcore then row("This removes the profile's Hardcore restrictions. Realm and route rules still apply.") end
        local t=E.ConnectedTrip
        if t and t.partner and t.partner.session then row("Applying ends this meeting session. Agree again under the new profile.") end
        if r.old.duo or p.duo then row("Partner credit stays separate. A disconnect cancels this preview.") end
        if AetherGuideCharDB.connectedTrip or (t and t:RunHeld()) then
            row("Finish or return from the current trip before switching profiles.")
            row("Return to trip",function() P.review=nil;open("trip") end)
        else
        row("Apply "..p.name,function()
            if P.review~=r or not P:Apply(r) then E:Print(E.L["Review this profile again outside combat. Your route is unchanged."]) end
            open("journey")
        end)
        end
        row("Cancel",function() if P.review==r then P.review=nil end;open("journey") end)
    else
        row("Active profile  /  "..P:Current().name)
        for _,v in ipairs(P.order) do row(v,choose(v)) end
        local names={}
        for k in pairs((saved() or {}).copies or {}) do names[#names+1]=k end
        table.sort(names)
        for _,v in ipairs(names) do row("Custom  /  "..v,choose(v)) end
        row("Create a named copy",function() P:Help() end)
        row("Return to Journey",function() open("journey") end)
    end
end
function P:Help()
    E:Print("/ag journey custom Name, Base, pace, detail, on/off")
    E:Print(E.L["Example  /ag journey custom Roamer, Adventure, explore, detailed, on"])
    E:Print(E.L["Pace  standard, quick, explore, thorough, careful, shared. Detail  standard, brief, detailed."])
end
function P:Command(rest)
    local cmd,arg=tostring(rest or ""):match("^%s*(%S+)%s*(.-)%s*$")
    cmd=cmd and cmd:lower()
    if cmd~="profiles" and cmd~="profile" and cmd~="custom" then return false end
    if inCombat() or not AetherGuideCharDB or E.saveBlocked then E:Print(E.L["Review profiles after combat or recovery."]);return true end
    self.review=nil
    if cmd=="custom" then
        local a,b,c,d,e=arg:match("^([^,]+),([^,]+),([^,]+),([^,]+),([^,]+)$")
        local toggle=clean(e):lower()
        local p=a and (toggle=="on" or toggle=="off") and self:Custom(clean(a),clean(b),clean(c):lower(),clean(d):lower(),toggle=="on")
        if not p then self:Help();return true end
        self.review=self:Preview(p)
    elseif arg~="" then
        self.review=self:Preview(arg)
        if not self.review then E:Print(E.L["Unknown profile. Use /ag journey profiles."]);return true end
    end
    E.CampaignJourney:Open("profiles")
    return true
end
function P:OfferPolicy(focus,hc)
    local p=self:Current()
    hc=hc or p.hardcore
    if hc or p.pace=="careful" then focus="safe"
    elseif p.pace=="quick" then focus="quick" end
    return focus,hc,p.pace
end
if E.AdventureDirector then
    local AD=E.AdventureDirector
    AD.CONTEXT[#AD.CONTEXT+1]=function(ctx)
        ctx.focus,ctx.hardcore,ctx.levelingPace=P:OfferPolicy(ctx.focus,ctx.hardcore)
    end
    AD.ADJUST[#AD.ADJUST+1]={id="levelingProfile",fn=function(o,ctx)
        if ctx.levelingPace=="explore" and (o.source=="worldDiscovery" or o.source=="storyPlaces" or o.source=="zoneStories" or o.source=="collections") then
            return 1.25,"Exploration profile"
        elseif ctx.levelingPace=="thorough" and (o.questId or o.source=="questMissed" or o.source=="questRewardChains" or o.source=="zoneCompletion") then
            return 1.2,"Quest coverage"
        end
        return 1
    end}
end
