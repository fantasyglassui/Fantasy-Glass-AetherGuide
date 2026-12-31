-- Keep the visit journal independent of walkthrough cursors, group packets,
-- guild sign-ups and wishlist evidence. Only local boss signals can add a kill.
local E=AetherGuide
local T,P=E.ConnectedTrip,E.JourneyGoals
local R={ids={"molten_core","onyxia_s_lair","blackwing_lair","zul_gurub","ruins_of_ahn_qiraj","temple_of_ahn_qiraj","naxxramas"}}
P.raids=R
local roles={tank=true,healer=true,damage=true}
function R:Find(key)
    for _,id in ipairs(self.ids) do
        if key==id then
            local g=E:GetGuide("endgame_raid_"..id)
            if g and g.purpose=="raid_walkthrough" and g.instanceId and type(g.bosses)=="table" then return g end
        end
    end
end
function R:Log()
    local a=AetherGuideCharDB and AetherGuideCharDB.raidVisits
    if a==nil then return {} end
    if type(a)~="table" or #a>P.VISITS then return end
    local count=0
    for i,v in pairs(a) do
        count=count+1
        if type(i)~="number" or i%1~=0 or i<1 or i>#a or type(v)~="table" or type(v.key)~="string"
            or not roles[v.role] or type(v.kills)~="table" or type(v.started)~="number"
            or (v.untilTime~=nil and type(v.untilTime)~="number") or (i>1 and not v.ended) then return end
    end
    if count~=#a then return end
    return a
end
function R:Current()
    local a=self:Log()
    local v=a and a[1]
    if v and not v.ended then return v end
end
local function expired(v)
    return v.untilTime and E.Now()>=v.untilTime
end
-- A positive, explicitly locked entry is useful evidence. An absent or
-- ambiguous name is not proof of availability. Never persist a "free" flag.
local function int(n,limit)
    return type(n)=="number" and n>=0 and n%1==0 and n<=(limit or 999999)
end
local function observe(self)
    self.observed=nil
    if E.saveBlocked or not AetherGuideCharDB or not GetNumSavedInstances or not GetSavedInstanceInfo then return end
    local ok,n=pcall(GetNumSavedInstances)
    n=ok and E.Plain(n)
    if type(n)~="number" or n<0 or n%1~=0 or n>100 then return end
    local times,ids,now={},{},E.Now()
    for i=1,n do
        local good,name,id,secs,diff,locked,_,high=pcall(GetSavedInstanceInfo,i)
        name,secs,locked=E.Plain(name),E.Plain(secs),E.Plain(locked)
        if not good or type(name)~="string" or type(locked)~="boolean" then return end
        if locked then
            if type(secs)~="number" or not (secs>0 and secs<31536000) or times[name] then return end
            times[name]=now+secs
            id,diff,high=E.Plain(id),E.Plain(diff),E.Plain(high)
            if int(id,9007199254740991) and id>0 and int(diff) and (high==nil or int(high,4294967295)) then
                ids[name]=("%.0f/%d/%d"):format(id,high or 0,diff)
            end
        end
    end
    self.observed={when=now,times=times,ids=ids,owner=AetherGuideCharDB}
end
function R:Pause()
    self.accepted,self.phase=nil,nil
end
function R:Observe()
    observe(self)
    local v=self.accepted
    if not v then return end
    local g=v==self:Current() and self:Find(v.key)
    local t,id
    if g then t,id=self:Reset(g) end
    if not g or expired(v) or (v.lockID and v.lockID~=id) or (t and not id) then self:Pause();return end
    if t then v.untilTime=math.min(v.untilTime or t,t);v.lockID=id end
end
function R:Reset(g)
    local s=self.observed
    local now=E.Now()
    if not s or s.owner~=AetherGuideCharDB or now<s.when or now-s.when>300 then return end
    local t=s.times[g.dungeon]
    if t and t>now then return t,s.ids[g.dungeon] end
end
function R:Refresh()
    if not T:Available() or not RequestRaidInfo then return false end
    local now=E.Now()
    if self.request and now-self.request<5 then return false end
    self.request=now
    self.observed=nil
    return pcall(RequestRaidInfo)
end
E:OnGameEvent("UPDATE_INSTANCE_INFO","JourneyRaids",function()
    R:Observe()
    E:FireEvent("PLANS_CHANGED")
end)
function R:Preview(key,role)
    if not T:Available() or not roles[role] then return false end
    E:LoadEndgame()
    local g=self:Find(key)
    if not g then return false end
    self.card={g=g,key=key,role=role,c=AetherGuideCharDB}
    return true
end
local function valid(b)
    return b and b==R.card and b.c==AetherGuideCharDB and T:Available() and R:Find(b.key)==b.g
end
function R:Start(b)
    if not valid(b) or self:Current() or P.Level()<60 then return false end
    local a=self:Log()
    if not a then return false end
    local t,id=self:Reset(b.g)
    local v={key=b.key,role=b.role,started=E.Now(),kills={},untilTime=t,lockID=id}
    table.insert(a,1,v)
    if #a>P.VISITS then table.remove(a) end
    AetherGuideCharDB.raidVisits=a
    self:Pause()
    if not t or id then self.accepted=v end
    b.start=nil
    return true
end
function R:Continue(b,v)
    if not valid(b) or not v or v~=self:Current() or v.key~=b.key or expired(v) then return false end
    local t,id=self:Reset(b.g)
    self:Pause()
    if v.lockID and id and id~=v.lockID then return false end
    v.role=b.role
    -- Old unbound visits with a reset cannot be associated by raid name.
    if not id or not v.lockID then return true end
    v.untilTime=math.min(t,v.untilTime or t)
    self.accepted=v
    return true
end
function R:Close(v)
    if not T:Available() or not v or v~=self:Current() then return false end
    v.ended=E.Now()
    self:Pause()
    return true
end
-- Called after the existing local encounter validator, even when the
-- walkthrough was already marked by a previous visit or another player.
function R:LocalKill(g,index)
    local v=self.accepted
    if not v or not g or E.saveBlocked or E.FoundationRecovery.closed or v~=self:Current() or expired(v)
        or self:Find(v.key)~=g or not g.bosses[index] or v.kills[index] then return false end
    local inside,id=E.Walkthrough:CurrentInstance()
    if not inside or tonumber(id)~=tonumber(g.instanceId) then return false end
    self.phase=nil
    v.kills[index]=true
    E:FireEvent("PLANS_CHANGED")
    return true
end
function R:Access(g)
    local side=P.Side()
    if g.instanceId==249 then
        if not side then return "Verify faction and access chain." end
        local id=side=="Alliance" and 6502 or 6602
        return "Access chain #"..id.."   /   "..P:Quest(id)
    elseif g.instanceId==409 then
        return "Shortcut #7848   /   "..P:Quest(7848)
    end
    return "Verify entry requirements and the intended entrance with the group."
end
local function rowsFor(rows)
    return function(s,fn) rows[#rows+1]={text=s,onClick=fn} end
end
local function lock(g)
    local t=R:Reset(g)
    return t and ("Saved   /   Reset in about "..math.ceil((t-E.Now())/60).." min") or "Check lockout   /   No fresh matching save"
end
local function refresh(row,open,page)
    row("Request saved instances from the game",function()
        if not R:Refresh() then E:Print(E.L["Refresh unavailable or just requested. Check the in-game raid panel."]) end
        open(page)
    end)
end
local function status(v,g)
    local n=0
    for i in ipairs(g.bosses) do if v.kills[i] then n=n+1 end end
    return ("%s   /   %s   /   %d of %d local kills"):format(g.dungeon,v.role,n,#g.bosses)
end
E.ActivityPages.raidVisits=function(_,rows,open)
    local row=rowsFor(rows)
    row("Back to long-term plans",function() open("plans") end)
    if not T:Available() then row("Review raids outside combat.");return end
    E:LoadEndgame()
    local a=R:Log()
    if not a then row("Check saved visits. Existing data unchanged.");return end
    local v=R:Current()
    local function preview(k,role)
        return function() if R:Preview(k,role) then open("raidCard") end end
    end
    if v then
        local g=R:Find(v.key)
        if g then row(status(v,g),preview(v.key,v.role)) end
        if expired(v) then row("Reset reached. Close the previous visit before starting another.")
        elseif R.accepted~=v then row("Visit paused. Verify the lockout before resuming.") end
        if R.closing==v then
            row("Confirm end of this visit and keep its results",function()
                if R:Close(v) then R.closing=nil;open("raidVisits") end
            end)
            row("Keep visit open",function() R.closing=nil;open("raidVisits") end)
        else row("Review ending this visit",function() R.closing=v;open("raidVisits") end) end
    end
    refresh(row,open,"raidVisits")
    for _,key in ipairs(R.ids) do
        local g=R:Find(key)
        if g then row(g.dungeon.."   /   "..lock(g),preview(key,v and v.key==key and v.role or "damage")) end
    end
    row("Recent visits   /   Latest eight including your current visit")
    for _,past in ipairs(a) do
        local g=R:Find(past.key)
        if past.ended and g then
            row(status(past,g).."   /   "..E.Ago(math.max(0,E.Now()-past.ended)).." ago")
            for i,b in ipairs(g.bosses) do if past.kills[i] then row("Confirmed   /   "..b.name) end end
        end
    end
end
E.ActivityPages.raidCard=function(_,rows,open)
    local row,b=rowsFor(rows),R.card
    row("All raids and visit history",function() open("raidVisits") end)
    if not valid(b) then row("Reopen the raid briefing outside combat.");return end
    local g,v=b.g,R:Current()
    row(g.dungeon.."   /   Preview as "..b.role)
    row(lock(g))
    refresh(row,open,"raidCard")
    if P.agenda then P.agenda:Watch(row,open,b) end
    row("Verify   /   "..R:Access(g))
    if g.instanceId==409 then row("Review the shortcut goal",function()
        if valid(b) and P:Preview(P.Core()) then open("planReview") end
    end) end
    if g.instanceId==249 and P.Side() then
        local q=P.Side()=="Alliance" and 7495 or 7490
        local stage=E.CampaignAudit:Evidence(q)
        if stage=="held" or stage=="ready" or stage=="done" then row("Follow-up   /   "..P:Quest(q)) end
    end
    if g.entrance then
        row(("Entrance reference   /   Map %d   /   %.1f, %.1f"):format(g.entrance.zoneMapId,g.entrance.x,g.entrance.y))
    end
    row("Verify entry, roster, role, travel and finish time with the organizer.")
    row("Optional   /   Review supplies and protected savings",function() open("planWeek") end)
    for _,role in ipairs({"tank","healer","damage"}) do
        local pick=role
        if role~=b.role then row("Preview as "..pick,function()
            if valid(b) and R:Preview(b.key,pick) then open("raidCard") end
        end) end
    end
    if v and v.key==b.key then
        row(status(v,g))
        local _,id=R:Reset(g)
        if v.lockID and id and v.lockID~=id then row("Different save. Close the old visit before starting another.")
        elseif expired(v) then row("Previous save expired. Close this visit in history.")
        elseif R.accepted~=v or b.role~=v.role then
            if not v.lockID or not id then row("Review only. Refresh saves or close this visit to start a separate record.")
            else row("Confirm same visit and accept "..b.role.." duties",function()
                if R:Continue(b,v) then open("raidCard") end
            end) end
        else
            row("Current visit   /   Local kills only")
            if g.instanceId==249 then row("Manual cue   /   /ag phase ground, air, landing or clear") end
            row("Pause for rejoin",function() if valid(b) and R.accepted==v then R:Pause();open("raidCard") end end)
        end
    elseif v then row("Finish the current visit first. This is a preview.")
    elseif P.Level()<60 then row("Preview only   /   Start a level 60 visit at 60.")
    else
        row("Starting a visit records local results only. It gives no entry or attendance credit.")
        row("Start visit as "..b.role,function() if R:Start(b) then open("raidCard") end end)
    end
    local inside,id=E.Walkthrough:CurrentInstance()
    if inside and id==g.instanceId and E.DungeonSync then
        for _,x in ipairs(E.DungeonSync:Reports(g)) do
            local boss=g.bosses[x.index]
            if boss then row("Group report only   /   "..boss.name.."   /   "..x.age.."s ago") end
        end
    end
    for i,boss in ipairs(g.bosses) do
        local j=i
        local down=v and v.key==b.key and v.kills[i]
        row((down and "Local kill   /   " or "Review   /   ")..boss.name,function()
            if valid(b) then b.index=j;open("raidBoss") end
        end)
    end
end
E.ActivityPages.raidBoss=function(_,rows,open)
    local row,b=rowsFor(rows),R.card
    row("Back to raid briefing",function() open("raidCard") end)
    if not valid(b) then return end
    local index=b.index
    local boss=b.g.bosses[index]
    if not boss then return end
    row(boss.name.."   /   "..b.role)
    local t=boss.tactics or {}
    if t.all then row(t.all) end
    if t[b.role] then row(t[b.role]) end
    local todo=boss.checklist and boss.checklist[b.role]
    for _,task in ipairs(todo or {}) do row(task) end
    if not t[b.role] then row("No specific "..b.role.." tactic. Confirm the assignment with the leader.") end
    if P.agenda then P.agenda:Boss(row,open,b,index) end
    row("Possible drops   /   Check eligibility. A kill alone never fulfills an item wish.")
    for _,id in ipairs(boss.loot or {}) do
        local item=id
        local name=boss.name.."   /   Item #"..item
        row("Review wish   /   "..T.craft.Name(item),function()
            if valid(b) and b.index==index and P:Preview({kind="item",id=item,target=1,name=name}) then open("planReview") end
        end)
    end
end
