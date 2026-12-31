-- Invitation preview. Consulting a walkthrough must not enter it or create a run.
local E=AetherGuide
local T=E.ConnectedTrip
local function add(list,text) list[#list+1]=text end

function T:RunPlan(r)
    if not self:Available() or not r or r~=self.run or r.owner~=AetherGuideCharDB then return end
    local g=r.g
    local w=E.Walkthrough
    local inside,iid,map=w:CurrentInstance()
    local match=inside and w:FindFor(iid,map)
    local here=match and match.id==g.id and (not iid or tonumber(iid)==tonumber(g.instanceId))
    local v={role=E.DungeonData:Role(),entered=here==true,block={},verify={},prepare={},personal={},group={},quests={}}
    local cost=self:Budget(r.fare,r.training)
    v.cost=cost
    v.anchor=self:Anchor()
    v.trip=AetherGuideCharDB.connectedTrip
    v.pin=v.trip and v.trip.pin
    v.fare,v.training=r.fare,r.training
    v.checkpoint=E.JourneyState.revision
    v.partyRevision=E.LevelingProfiles:PartyRevision()
    v.partnerPlan=self.partner and self.partner.plan
    if not cost then add(v.verify,"Check your balance and reserves.")
    elseif cost.unfunded>0 then add(v.block,"Insufficient cash for this itinerary. Compare a cheaper trip.")
    elseif cost.short>0 then add(v.block,"Planned costs reach protected savings. Defer a cost or review reserves.") end
    if here then v.entry="Inside this instance"
    elseif inside and match then v.entry="Inside another instance"
    else v.entry="Entry unconfirmed" end
    if not here then
        add(v.verify,"Confirm instance access, required keys and personal lockout with the group.")
    end
    local ent=g.entrance
    v.entrance=ent and ent.zoneMapId and ("Map "..ent.zoneMapId)
    if not v.entrance then add(v.verify,"Confirm the entrance before traveling.") end
    if ent and tonumber(ent.x) and tonumber(ent.y) and v.entrance then
        v.entrance=v.entrance..("   %.1f, %.1f"):format(ent.x,ent.y)
    end
    local d=E.DungeonCompanion
    local f=d:BriefFacts(g,false)
    if f.minLevel and (not f.level or f.level<f.minLevel) then
        add(v.verify,"Under the suggested range. Check the entry rule. Recommended level "..f.minLevel..".")
    end
    for _,q in ipairs(f.quests or {}) do
        if q.state=="log" or q.state=="take" or q.state=="ready" then
            local label=q.state=="log" and "Open" or q.state=="take" and "Pickup" or "Turn in"
            add(v.quests,label.."   /   "..q.title.."   #"..q.questId)
        end
    end
    if #v.quests==0 then add(v.quests,"No open objectives identified. Verify the quest log.") end
    local dp=E.DungeonPrep
    if dp then
        local facts=dp:Facts(g)
        for _,x in ipairs(dp.RoleChecks(facts,v.role)) do
            if x.ok==false and x.key~="level" and x.key~="quests" then add(v.prepare,x.text) end
        end
    end
    v.wishes=f.wishes
    v.best=f.best
    local runs=AetherGuideCharDB.walkthroughRuns
    local run=runs and runs[g.id]
    for i,b in ipairs(g.bosses or {}) do
        local mine=run and run.killed and run.killed[i]
        local seen=mine and run.localKills and run.localKills[i]
        v.personal[i]=(b.name or ("Boss "..i)).."   /   "..(seen and "Local kill" or mine and "Earlier record, source unknown" or "No local kill confirmed")
    end
    -- Old WK packets cannot identify a particular reset, wing or difficulty.
    if here and E.DungeonSync then
        for _,x in ipairs(E.DungeonSync:Reports(g)) do
            add(v.group,("%s reported %s down   /   %ds ago"):format(x.sender,g.bosses[x.index].name or "a boss",x.age))
        end
    end
    local p=self.partner
    if p:Check() and p.plan and p.plan.state=="agreed" then v.meeting=p.plan.label end
    return v
end

-- A review is a snapshot of the itinerary and return. Never approve a
-- different charge, quest checkpoint, inventory detour or party state.
function T:StillReviewed(r,v)
    if not v or not v.anchor or not v.cost or #v.block>0 then return false end
    local current=self:RunPlan(r)
    if not current or #current.block>0 or not current.cost or current.anchor~=v.anchor
        or current.fare~=v.fare or current.training~=v.training or current.checkpoint~=v.checkpoint
        or current.partyRevision~=v.partyRevision or current.partnerPlan~=v.partnerPlan
        or current.trip~=v.trip or current.pin~=v.pin or current.role~=v.role
        or current.meeting~=v.meeting or current.entered~=v.entered then return false end
    local a,b=v.cost,current.cost
    return a.money==b.money and a.total==b.total and a.goal==b.goal and a.short==0 and b.short==0
end
E.ActivityPages.tripRun=function(_,rows,open)
    local function row(s,fn) rows[#rows+1]={text=s,onClick=fn} end
    row("Back to the solo plan",function() open("trip") end)
    if E.JourneyGoals then row("Raid visits and role briefings",function() open("raidVisits") end) end
    local r=T.run
    local v=T:RunPlan(r)
    if not v then row("Select a dungeon again from Journey outside combat.");return end
    local g=r.g
    row((g.dungeon or g.title).."   /   "..v.role.."   /   "..v.entry)
    if T.expedition then
        local choices=T.expedition.Optional(g)
        for i,b in ipairs(g.bosses or {}) do
            if choices[i] then row("Optional encounter   /   "..b.name.."   /   Agree before skipping") end
        end
    end
    if v.entrance then row("Entrance   /   "..v.entrance) end
    local key,chapter,i=T:Anchor()
    if key then
        row("Solo alternative   /   "..chapter.title.."   /   Step "..i)
        if v.trip then row(v.pin and "Return to your pin, then the detour and chapter." or "Return to the paused detour before the chapter.") end
    end
    if v.cost then
        local money=E.Workshop.Money
        row("Fare "..money(r.fare).."   /   Training "..money(r.training).."   /   Spendable "..money(v.cost.free))
        if v.cost.short>0 then row("Short by "..money(v.cost.short).." with savings protected.") end
    end
    row("Keep solo route and decline costs",function()
        if T.run==r then T.run=nil end
        open("trip")
    end)
    row(v.best and ("Best previous run   /   "..math.ceil(v.best/60).." min") or "No personal run time available")
    local function section(title,list,empty)
        row(title)
        if #list==0 then row(empty) end
        for _,s in ipairs(list) do row(s) end
    end
    section("Confirmed blockers",v.block,"None identified for this plan.")
    section("Verify before proceeding",v.verify,"Recheck if the group or route changes.")
    section("Optional preparation",v.prepare,"No additional preparation identified.")
    section("Your quest log and pickups",v.quests)
    row(v.wishes and ("Wish list   /   "..v.wishes.." remaining") or "Wish list unavailable")
    section("Group reports   /   Run and position unverified",v.group,"No current group reports.")
    row(v.meeting and ("Agreed meeting   /   "..v.meeting) or "Agree on a landmark before following the group.")
    section("Your own walkthrough",v.personal,"No encounter history.")
    if E.JourneyGoals and E.JourneyGoals.agenda then E.JourneyGoals.agenda:Run(row,open,r) end
    row("Practice boss guidance by role",function() open("tripBoss") end)
    if T.recovery then
        if T.recovery:Note() then T.recovery:Rows(row,open)
        elseif not v.anchor or #v.block>0 or not v.cost then
            row("Keep the solo route until the return and planned costs are clear.")
        else
            row("Pauses the current campaign or detour. Check blockers before entering.")
            row("Save return point for this run",function()
                if T.recovery:Pause(r,v) then open("tripRecover") else E:Print(E.L["The run changed. Check the route and costs again."]);open("tripRun") end
            end)
        end
    end
    row("Refresh readiness",function() open("tripRun") end)
end
