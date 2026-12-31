local E=AetherGuide
local T=E.ConnectedTrip
local P=T.partner
local function money(n)
    return E.Workshop and E.Workshop.Money(n) or (n.." copper")
end
local function refresh(page)
    if T:Available() then E.CampaignJourney:Open(page or "trip") end
end
local function action(fn,page)
    local c=AetherGuideCharDB
    return function()
        if not T:Available() or c~=AetherGuideCharDB then return end
        if not fn() then E:Print(E.L["This plan is unavailable or changed. Review the current details."]) end
        refresh(page)
    end
end
local function stocks(row,p)
    row(tostring(p.project.name).."  /  "..p.missing.." missing")
    for _,l in ipairs(p.lines) do
        local name=E.Workshop and E.Workshop.Name(l.id) or "Item"
        row(("%s #%d   %d of %d ready"):format(name,l.id,l.ready,l.need))
        row(("%d carried   /   %d locked   /   %d missing"):format(l.carried,l.locked,l.missing))
        if l.missing>0 and E.ProfAlts then
            local me=E.ProfAlts:Me()
            local n=me and me.bank and me.bank[l.id]
            if n and n>0 then row("Last bank visit  /  "..n.." seen. Withdraw up to "..math.min(l.missing,n)..".") end
            local others=E.ProfAlts:OthersText(l.id)
            if others then row("Last seen "..others..". Transfer before counting.") end
        end
    end
    row("Change locked quantity with /ag journey trip lock ITEMID COUNT")
    local a=T.pending
    if a and a.owner==p.c then
        row(("Lock #%d   %d > %d"):format(a.id,a.old,a.quantity))
        for _,r in ipairs(a.rows) do
            row(("%s   %d > %d allocated"):format(tostring(r.project.name),r.old,r.assigned))
        end
        row("Confirm allocation",action(function() return T:ApplyLock(a) end))
        row("Keep existing allocation",action(function() if a==T.pending then T.pending=nil;return true end end))
    end
end
local function project(row,t,open)
    if t and t.outing and T.atlas then T.atlas:ResumeRows(row,open,t);return end
    if t~=nil and not T:Owns(t) then
        row("Return point changed. The current chapter will stay as it is.")
        row("Forget the old trip",action(function() return T:Forget(t) end))
        return
    end
    if t and t.supplied then
        if T:Supplied(t) then
            row("Project supplied. Materials released for crafting. Leveling remains paused.")
            row("Resume leveling",action(function() return T:Finish(t) end))
        else
            row("Project changed. Check your current bags and project.")
            row("End gathering early and resume",action(function() return T:Finish(t,true) end))
        end
        return
    end
    local p=T:Supply(t)
    if not t then
        for _,skill in ipairs({"Mining","Herbalism"}) do
            local name=skill
            row("Plan "..name.." session",function() T.workshop.name=name;open("tripSkills") end)
        end
    elseif type(t.skill)=="table" then
        local plan=T.workshop:Plan(t.skill.name,t)
        if plan then
            row(plan.name.."   /   "..(plan.skill or "?").." of "..plan.target.."   /   Stop "..plan.index)
            row(T.workshop:Text(plan))
            row("Review circuit",function() open("tripSkills") end)
        else row("Circuit unavailable. End the session to return safely.") end
    end
    if p then stocks(row,p)
    elseif t and t.skill and t.project=="" then row("Dedicated skill session")
    elseif not t then
        row("Select an active chapter and an open project with items.")
        row("/ag project new Supplies   /   /ag project add 2770 10")
    else row("Check the pinned project and your bags before resuming.") end
    if t then
        if t.pin then
            row("Personal pin   /   Gathering paused")
            row("Back to gathering",action(function() return T:Back(t) end))
        else
            if t.skill then
                if p and p.missing==0 then row("Project supplied. Your skill session remains active.") end
                if T.workshop:Reached(t) then row("Resume leveling",action(function() return T:Finish(t) end)) end
            elseif p and p.missing==0 then
                row("Mark project supplied and stay paused for crafting",action(function() return T:CloseGathering(t,p) end))
                row("Resume leveling",action(function() return T:Finish(t) end))
            else
                row("Gathering   /   Only items received in your bags count.")
                if p and E.GatheringSupply and E.GatheringIntel then
                    for _,l in ipairs(p.lines) do
                        if l.missing>0 then
                            local names=E.GatheringSupply.Nodes(l.id)
                            if #names>0 then
                                local name=names[1]
                                row("Preview local gathering loop for "..name,action(function()
                                    local current=T:Supply(t)
                                    if not current or current.key~=p.key or current.project~=p.project or current.missing==0
                                        or t.pin or T:RunHeld() then return false end
                                    local map=E.MyPins:Here()
                                    local route=map and E.GatheringIntel:Make(map,{name},true)
                                    if not route then E:Print(E.L["No mapped loop here. Continue manually."]);return true end
                                    E.GatheringIntel:PrintRoute(route)
                                    return true
                                end))
                                break
                            end
                        end
                    end
                end
            end
            for n,pin in ipairs(AetherGuideDB.myPins or {}) do
                if n>5 then break end
                local index,point=n,pin
                if type(pin)=="table" then row("Visit pin "..n.."   "..E.MyPins.Name(pin),
                    action(function() return T:Visit(t,index,point) end)) end
            end
            row("End gathering early and resume",action(function() return T:Finish(t,true) end))
        end
    elseif p and p.missing>0 then
        row("Terrain and spawns uncertain. Check skill, bag space and the walk back.")
        row("Pause chapter and gather",action(function() return T:Start(p) end))
    end
end
local function financial(row,open)
    local r=T.run
    if r and r.owner~=AetherGuideCharDB then r=nil end
    local b=T.funds:Quote(r and r.fare or 0,r and r.training or 0)
    if b then
        row("On hand  "..money(b.money).."   /   Savings goal  "..money(b.goal))
        row("Spendable  "..money(b.free))
    else row("Spendable funds unknown. Check your money and savings.") end
    row("Review savings and expenses",function() open("tripFunds") end)
    row("/ag journey trip reserve COPPER   /   Set the character floor")
    local farm=E.Economy and E.Economy:Session()
    if farm then row(E.Economy.SessionLine(E.Economy.Summary(farm)))
    else row("Include the round trip with /ag farm start before leaving and /ag farm stop on return.") end
    if not r then
        row("Compare a dungeon with your solo route")
        row("/ag journey trip run FARE TRAINING NAME   (costs in copper)")
        return
    end
    local g=r.g
    row((g.dungeon or g.title).."   /   "..E.DungeonData:Role())
    if b then
        T.funds:Impacts(row,b)
        row("Fare "..money(r.fare).."   /   Training "..money(r.training))
        if b.unfunded>0 then row("Blocked   /   You lack "..money(b.unfunded).." even before savings.") end
        if b.short>0 then row("Short by "..money(b.short).." with savings protected.")
        else row("After costs   /   "..money(b.free-b.total).." spendable") end
    end
    row("Review readiness and group reports",function() open("tripRun") end)
    local entrance=g.entrance and g.entrance.zoneMapId
    row(entrance and ("Entrance map "..entrance) or "Verify the entrance and travel time.")
    if E.DungeonCompanion and E.DungeonCompanion.BriefFacts then
        local f=E.DungeonCompanion:BriefFacts(g,false)
        row(("Quests   /   %d held   /   %d to pick up"):format(f.log,f.take))
        if f.minLevel then row("Suggested level "..f.minLevel..". Check actual entry rules.") end
        row("Optional preparation   /   "..(f.wishes or 0).." wish list items   /   "..#f.bosses.." bosses")
        row(f.best and ("Personal best   /   "..math.ceil(f.best/60).." min") or "Duration unknown")
    end
    if g.instanceId then row("Review quests and rewards",function() open("checklist:"..g.instanceId) end) end
    row("Decline costs and keep the solo plan",action(function()
        if T.run==r then T.run=nil;return true end
    end))
end
local function meeting(row)
    row("Partner catch-up   /   No quest credit or stock is shared.")
    local audience=P:Audience()
    row("Recipient   /   "..(audience or "Confirm one connected party member"))
    row("Shared only for this meeting   /   Place, agreement, expiry and your optional ready quest ID.")
    local plan=P.plan or P.draft
    local line=P:Manual(plan and plan.label)
    if line then
        row("Manual chat   /   "..line)
        if E.OpenCopyText then
            row("Copy meeting text for manual chat",function()
                if T:Available() and (P.plan or P.draft)==plan and P:Audience()==audience then
                    E.OpenCopyText("Meeting text   /   Send manually",line)
                end
            end)
        end
    end
    if T.safety and T.safety.hold then
        row("Hold   /   "..T.safety.hold)
        if T.safety.landmark then row("Last agreement   /   "..T.safety.landmark.."   /   Verify access before regrouping.") end
        if not P.plan then
            row("Continue independently",action(function()
                if P.plan then return false end
                P:Revoke()
                T.safety:Clear()
                return true
            end))
        end
    end
    if not P:Compatible() then
        row("This partner uses an older meeting format. Confirm manually in party chat.")
        return
    end
    if not P:Check() then
        row("Use party chat manually or enable group sharing with one partner.")
        row("Scope   /   Meeting place and optional ready quest ID. One party member only.")
        local offered=UnitGUID and E.Plain(UnitGUID("party1"))
        row("Allow meeting notes for 5 minutes",action(function()
            return offered and UnitGUID and E.Plain(UnitGUID("party1"))==offered and P:Audience()==audience and P:Enable()
        end))
    else
        row("Meeting access   /   "..P:Seconds(P.session).."s remaining")
        local p=P.plan
        if p then
            row("Meeting note   /   "..p.label.."   /   "..p.state.."   /   "..P:Seconds(p).."s left")
            if p.state=="agreed" then
                local state=P:Status()
                if state then row(state) end
                if not p.localReady then row("/ag journey trip ready QUESTID   /   Send readiness for your held quest") end
            end
            if T.safety and T.safety.warning then row("Warning   /   "..T.safety.warning) end
            row("Decline or end this meeting",action(function() return P:Decline(p) end))
            if p.state=="received" then row("Accept this meeting",action(function() return P:Accept(p) end)) end
        elseif P.draft then
            local d=P.draft
            row("Review meeting   /   "..d.label.."   /   "..P:Seconds(d).."s left at review")
            row("Send to your partner for up to 2 minutes",action(function() return P:SendDraft(d) end))
            row("Cancel meeting draft",action(function() if P.draft==d then P.draft=nil;return true end end))
        else row("/ag journey trip meet PLACE   /   Preview a meeting note") end
        row("Revoke partner access",action(function() return P:Revoke() end))
    end
end
E.ActivityPages.tripFunds=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Back to Journey plans",function() open("trip") end)
    if T:Available() then T.funds:Rows(row,action) end
end
E.ActivityPages.tripSkills=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Back to Journey plans",function() open("trip") end)
    if T:Available() then T.workshop:Rows(row,open,action) end
end
E.ActivityPages.trip=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    if not T:Available() then row("Review your trip outside combat after loading.");return end
    local c=AetherGuideCharDB
    local key,g,i=T:Anchor()
    local profile=E.LevelingProfiles:Current()
    if T.expedition then row("Group adventures and collections",function() open(T:RunHeld() and "tripRecover" or "expeditions") end) end
    if T.town then row("Town planner   /   Atlas, gear, crafting and gold",function() open("tripTown") end) end
    if E.JourneyGoals then row("Long-term plans and raid visits",function() open("plans") end) end
    if key then row("Solo return   /   "..g.title.."   /   Step "..i) end
    if profile.hardcore then row("Hardcore   /   Hold unsafe travel. Check the route before leaving.") end
    if profile.duo then row("Wait for both players before an escort. Check your own quest log.") end
    if not c.connectedTrip and not T:RunHeld() then row("Compare leveling profiles   /   "..profile.name,function() open("profiles") end) end
    if T.atlas then
        row("Collections and discovery",function() open("tripAtlas") end)
        row("Reputation targets",function() open("tripStanding") end)
        row("Friends and guild plans",function() open("tripSocial") end)
    end
    if T.recovery and T.recovery:Note() then T.recovery:Rows(row,open)
    else project(row,c.connectedTrip,open) end
    financial(row,open)
    if T.craft then row("Crafting queue and materials",function() open("tripCraft") end) end
    if T.market then row("Review pinned auctions",function() open("tripMarket") end) end
    meeting(row)
    row("Back to Journey",function() open("journey") end)
end
function T:Command(rest)
    local word,args=tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word=word:lower()
    if word=="field" or word=="playtest" or word=="checks" then
        E:Print(E.L["Field recording is retired. Use /ag journey trip."])
        return true
    end
    if word~="trip" then return false end
    if not self:Available() then E:Print(E.L["Review your trip after loading and outside combat."]);return true end
    local op,a=args:match("^(%S*)%s*(.-)$")
    local t=AetherGuideCharDB.connectedTrip
    local ok,page=false,nil
    if args=="" then ok=true
    elseif self.town and self.town.commands[op] then
        ok,page=self.town:Command(op,a)
    elseif op=="collect" and self.atlas then ok,page=true,"tripAtlas"
    elseif op=="find" and self.atlas and #a>0 and #a<=64 and not a:find("[%c|]") then
        self.atlas.query=a:lower();self.atlas.page=1;ok,page=true,"tripAtlas"
    elseif op=="discover" and self.atlas then ok,page=true,"tripWorld"
    elseif op=="rep" and self.standing then
        local fid,goal=a:match("^(%d+)%s+(%d+)$")
        ok,page=a=="" or self.standing:Preview(tonumber(fid),tonumber(goal)),"tripStanding"
    elseif op=="social" and self.social then ok,page=true,"tripSocial"
    elseif op=="guild" and self.social then ok,page=true,"tripGuild"
    elseif (op=="event" or op=="offer") and self.social then ok,page=self.social:Command(op,a),"tripGuild"
    elseif op=="recover" and self.recovery then ok,page=true,"tripRecover"
    elseif op=="craft" and self.craft then ok,page=true,"tripCraft"
    elseif op=="market" and self.market then ok,page=true,"tripMarket"
    elseif op=="incoming" and self.market and a:match("^%d+$") then ok,page=self.market:Mark(tonumber(a)),"tripMarket"
    elseif op=="fund" then
        local n,target,name=a:match("^(%d+)%s+(%d+)%s+(.+)$")
        self.funds.pending=self.funds:Preview(name,tonumber(n),tonumber(target))
        ok,page=self.funds.pending,"tripFunds"
    elseif op=="spend" then
        local x,y=a:match("^(%d+)%s+(%d+)$")
        local first,second=tonumber(x),tonumber(y)
        ok,page=self.funds:Quote(first,second),"tripFunds"
        self.funds.cart=ok and {first=first,second=second,owner=AetherGuideCharDB} or nil
    elseif op=="funds" then ok,page=true,"tripFunds"
    elseif op=="reserve" and a:match("^%d+$") then ok=self:Reserve(tonumber(a))
    elseif op=="lock" then
        local id,n=a:match("^(%d+)%s+(%d+)$")
        self.pending=self:LockPreview(tonumber(id),tonumber(n))
        ok=self.pending
    elseif op=="run" then
        local f,b,name=a:match("^(%d+)%s+(%d+)%s+(.+)$")
        ok=self:Compare(name,tonumber(f),tonumber(b))
    elseif op=="pin" and a:match("^%d+$") then ok=self:Visit(t,tonumber(a),(AetherGuideDB.myPins or {})[tonumber(a)])
    elseif op=="meet" then ok=P:Draft(a)
    elseif op=="ready" and a:match("^%d+$") then ok=P:Ready(P.plan,tonumber(a))
    elseif op=="revoke" and a=="" then ok=P:Revoke()
    end
    if not ok then E:Print(E.L["Unable to apply that request. Check the trip details."]) end
    refresh(page)
    return true
end
