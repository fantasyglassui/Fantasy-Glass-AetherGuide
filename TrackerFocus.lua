-- One shared description for the trip card and on-screen tracker.
-- Never substitute bank holdings or the inactive chapter's task.
local E=AetherGuide
local T,C,G=E.ConnectedTrip,E.ConceptA,E.GlassFrame
local L=E.L
local F={}
E.TrackerFocus=F
function F:Read()
    local c=AetherGuideCharDB
    local t=c and c.connectedTrip
    local r=T.recovery
    local run=r and r:Note()
    if run then
        local guide=E:GetGuide(run.guide)
        local title=guide and (guide.dungeon or guide.title) or "Dungeon visit"
        local back=(run.pin and "Pin and detour" or run.trip and "Paused detour" or "Campaign")..
            "   /   Step "..tostring(run.index or "?")
        return {t=t,run=run,title=title,note=run.stage or "Verify entry",label="Review run",
            back=back,warning=T.safety.hold}
    end
    if not t then return end
    local x={t=t,title="Review interrupted trip",back="Check the saved chapter before resuming.",label=L["Review trip"]}
    local g,i,p=T:ReadTrip(t)
    if not g then return x end
    x.back=L["Return"].."   /   "..g.title.."   /   "..L["Step"].." "..i
    if t.supplied then
        if T:Supplied(t) then
            x.title="Project supplied"
            x.note="Craft when ready. Your chapter is paused."
            x.label,x.finish,x.progress=L["Resume leveling"],true,1
        end
        return x
    end
    if t.town and T.town then
        local stop=T.town:Current(t.outing)
        x.title=stop and stop.name or "Check town itinerary"
        x.note="Town visit   /   Verify the stop before continuing."
        x.label=L["Review trip"]
        return x
    end
    if t.outing then x.title="Collection visit";x.note="Check the destination and your own progress.";return x end
    if p and #p.lines>0 then
        local line=p.lines[1]
        for _,v in ipairs(p.lines) do if v.missing>0 then line=v;break end end
        x.title=T.craft.Name(line.id)
        x.ready,x.need=line.ready,line.need
        x.note=(L["%d of %d ready   /   %d reserved"]):format(line.ready,line.need,line.locked)
        x.progress=math.min(1,line.ready/math.max(1,line.need))
    end
    if t.pin then
        x.title=L["Visit personal pin"]
        x.label=L["Back to gathering"]
        x.back=L["Gathering paused"].."   /   "..x.back
        x.pin=t.pin
    elseif t.skill then
        local plan=T.workshop:Plan(t.skill.name,t)
        if plan then
            x.title=plan.name.."   /   Stop "..plan.index
            x.note=T.workshop:Text(plan)
            if T.town then
                local timer,due=T.town.Timer(t)
                if timer then x.note=timer.."   /   "..x.note end
                if due then x.warning=timer end
            end
            x.progress=math.min(1,(plan.skill or 0)/plan.target)
        end
        x.finish=T.workshop:Reached(t)
    elseif p then x.finish=p.missing==0 end
    if x.finish then x.label=L["Resume leveling"] end
    if T.safety.hold then x.warning=T.safety.hold end
    return x
end
local function open()
    if T:Available() then E.CampaignJourney:Open(T:RunHeld() and "tripRecover" or "trip") end
end
function F:Return(x)
    if not T:Available() or not x or AetherGuideCharDB.connectedTrip~=x.t then return end
    if x.run or T:RunHeld() then
        if x.run==T.recovery:Note() then open() end
        return
    end
    local changed
    if x.pin and x.pin==x.t.pin then changed=T:Back(x.t)
    elseif x.finish and not x.t.pin then changed=T:Finish(x.t) end
    if not changed then open() end
    C:ReflowTracker()
    if C:IsShown() then C:Render() end
end
function F:Dashboard(cards,g,i,s)
    local x=self:Read()
    if not x then return cards end
    local hero={glassHero=true,key="guide",title=x.title,lines={x.note or L["Trip in progress"]},
        inspect={label=L["Trip details"],run=open}}
    local focus={title=x.back,key="objective",kicker=L["Saved return"],lines={},progress=x.progress,
        actions={{label=x.label,primary=true,run=function() F:Return(x) end}}}
    if x.warning then focus.lines[1]={label="!   "..x.warning,tone="danger"} end
    if g and s then focus.lines[#focus.lines+1]=C.GlassDescribe(s) end
    local other={title=L["Trip planning"],actions={
        {label=L["Project and supplies"],run=open},
        {label=L["View Atlas"],run=function() C:SetTab("atlas") end},
        {label=L["Long-term goals"],run=function() E.CampaignJourney:Open("plans") end}}}
    return {hero,focus,other}
end
function F:Draw(x,body,width,record)
    record.trip=x
    record.title=x.title
    local y=G.Line(body,x.title,0,0,width,18,"white","bold",true,6)
    if x.note then y=G.Line(body,x.note,0,y,width,13,"accent","bold",true,6) end
    if x.progress then y=G.Progress(body,x.progress,0,y,width) end
    if x.warning then
        record.warnings[1]=x.warning
        y=G.Warning(body,"!   "..x.warning,0,y,width,12,true)+8
    end
    return G.Line(body,x.back,0,y,width,13,"muted",nil,true,6)
end
function F:Footer(tracker,x)
    for _,b in ipairs(C.glassTrackerButtons) do b.button:SetShown(x==nil) end
    if not x then
        if tracker.returnTrip then tracker.returnTrip:Hide();tracker.tripDetails:Hide() end
        return
    end
    if not tracker.returnTrip then
        tracker.returnTrip=G.Button(tracker)
        tracker.tripDetails=G.Button(tracker)
    end
    local m=C.glassTrackerMeasures
    local room=m.width-2*m.pad
    local left=math.floor((room-m.gap)*.35)
    local function position(b,label,fn,at,w,kind)
        G.Style(b,label,fn,kind)
        G.SetFont(b.label,12,"bold")
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT",tracker,"BOTTOMLEFT",at,math.floor((m.foot-m.buttonH)/2))
        b:SetSize(w,m.buttonH);G.FitLabel(b);b:Show()
    end
    position(tracker.tripDetails,L["Journey"],function() E.CampaignJourney:Open("journey") end,m.pad,left)
    position(tracker.returnTrip,x.label,function() F:Return(x) end,m.pad+left+m.gap,room-left-m.gap,"primary")
end
function F:Tip(record,step,guide,index)
    if not step or E:IsPaused() or C.U.Fighting() or (T.safety and T.safety.hold) then return end
    if E.LevelingProfiles and not E.LevelingProfiles:Current().optional then return end
    local key=(guide and guide.id or "").."/"..tostring(index)
    if self.dismissed==key then return end
    local first=C.AdviceLines(step,guide,index,"tracker",1)[1]
    if not first then
        for _,fn in ipairs(E.TrackerQuietLines or {}) do
            local v=C.U.Safe(fn)
            if type(v)=="string" and v~="" then first={text=v};break end
        end
    end
    if first then
        record.tipKey=key
        record.advice[1]=first.text
        return first
    end
end
function F:Dismiss()
    local r=C.glassTrackerLayout
    if r and r.tipKey then self.dismissed=r.tipKey;C:ReflowTracker() end
end
local function refresh()
    C:ReflowTracker()
    if C:IsShown() and C.tab=="home" and not C.embedded and not C.U.Fighting() then C:Render() end
end
local later=E:Coalesce("companionTrip",refresh,.1,.45,"TrackerFocus")
E:RegisterCallback("PAUSE_CHANGED",later)
E:RegisterCallback("TRIP_PARTNER_CHANGED",later)
E:RegisterCallback("TRIP_RUN_CHANGED",later)
E:RegisterCallback("LEVELING_PROFILE_CHANGED",later)
E:RegisterCallback("CRAFT_PROJECTS_CHANGED",function()
    if AetherGuideCharDB and AetherGuideCharDB.connectedTrip then later() end
end)
E:OnGameEvent("BAG_UPDATE_DELAYED","TrackerFocus",function()
    if AetherGuideCharDB and AetherGuideCharDB.connectedTrip then later() end
end)
