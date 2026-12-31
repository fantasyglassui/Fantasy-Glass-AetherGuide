-- A single private checkpoint. The campaign stays selected during a planned
-- run. A reload never authenticates a new instance or a new party.
local E=AetherGuide
local T=E.ConnectedTrip
local R={}
T.recovery=R
function R:Note()
    local p=AetherGuideCharDB and AetherGuideCharDB.tripRunNote
    if type(p)=="table" and p.v==1 and type(p.guide)=="string" and type(p.anchor)=="string"
        and type(p.kills)=="table" and type(p.iid)=="number" then return p end
end
function R:Held()
    return self:Note() or (AetherGuideCharDB and AetherGuideCharDB.connectedTrip)
end
local function valid(p)
    local t=AetherGuideCharDB.connectedTrip
    return p and R:Note()==p and T:Available() and E:IsPaused() and p.anchor==T:Anchor()
        and ((not p.trip and not t) or (t and T:Owns(t) and p.trip==t.project and p.outing==t.outing and (not not p.pin)==(t.pin~=nil)))
end
local function stop()
    if T.target and E.MyPins and T.target==E.MyPins.target then E.MyPins:Stop() end
    T.target=nil
end
local function refresh()
    if E.ResetTravelHint then E:ResetTravelHint() end
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    E:FireEvent("TRIP_RUN_CHANGED")
end
-- Only a local decision may point to the exterior entrance. Never restore
-- that temporary direction after zoning, loss of evidence or reload.
function R:Direction(p)
    if self.destination~=p or not valid(p) or E.Walkthrough:CurrentInstance()
        or E:IsHardcoreProfile() or (E.MyPins and E.MyPins.target) then return end
    local g=E:GetGuide(p.guide)
    local e=g and g.entrance
    if not e or tonumber(g.instanceId)~=p.iid or not E.Travel or not E.Travel.ToWorld then return end
    local map,x,y=tonumber(e.zoneMapId),tonumber(e.x),tonumber(e.y)
    if not (map and map>0 and x and x>0 and x<100 and y and y>0 and y<100) then return end
    local point=E.Travel.ToWorld(map,x/100,y/100)
    local me=E.Travel:PlayerWorld()
    if not point or not me or point.cont~=me.cont then return end
    if E.MyPins and E.MyPins.Arrived(point,me) then
        self.destination=nil
        return
    end
    return {target=point,text="Entrance only   /   "..(g.dungeon or g.title)..". Check the route and meet your party."}
end
function R:Point(p)
    if not p or self:Note()~=p then return false end
    self.destination=p
    if not self:Direction(p) then self.destination=nil;return false end
    refresh()
    return true
end
function R:Pause(run,preview)
    if not T:Available() or self:Note() or not run or run~=T.run or run.owner~=AetherGuideCharDB then return false end
    if not T:StillReviewed(run,preview) then return false end
    local t=AetherGuideCharDB.connectedTrip
    local key,g,i=T:Anchor()
    local iid=tonumber(run.g.instanceId)
    if not key or not iid or (t and not T:Owns(t)) or (not t and E:IsPaused())
        or (E.MyPins.target and T.target~=E.MyPins.target) then return false end
    local p={v=1,anchor=key,chapter=g.id,index=i,guide=run.g.id,iid=iid,trip=t and t.project,
        outing=t and t.outing,pin=t and t.pin~=nil,kills={},at=E.Now(),stage="Awaiting entry"}
    stop()
    AetherGuideCharDB.tripRunNote=p
    E:ClearOwnedWaypoint()
    if not t then E:SetPaused(true) end
    if T.partner.session then T.partner:Revoke() end
    refresh()
    return true
end
function R:Inside(p)
    local w=E.Walkthrough
    local inside,iid,map=w:CurrentInstance()
    if not p or not inside or not iid or tonumber(iid)~=p.iid then return end
    local g=w:FindFor(iid,map)
    if g and g.id==p.guide then return g end
end
function R:Join(p)
    if not valid(p) then return false end
    if E:IsHardcoreProfile() and (not UnitIsDeadOrGhost or E.Plain(UnitIsDeadOrGhost("player"))~=false) then return false end
    local g=self:Inside(p)
    if not g then return false end
    self.destination=nil
    self.live={p=p,g=g}
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    p.stage="Inside   /   Confirm party and instance save separately"
    E.Walkthrough:WatchKills(true)
    refresh()
    return true
end
function R:Interrupt(reason)
    local p=self:Note()
    if not p or E.saveBlocked then return end
    self.live,self.destination=nil,nil
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    p.stage=reason
    T.boss:Clear()
    T.partner:Reset()
    if E.DungeonSync then E.DungeonSync:ForgetReports() end
    E:FireEvent("TRIP_RUN_CHANGED")
end
function R:Record(g,i)
    local a=self.live
    local p=self:Note()
    if not a or not p or a.p~=p or E.saveBlocked or a.g~=g or self:Inside(p)~=g then return end
    local b=g.bosses and g.bosses[i]
    local k=b and tonumber(b.npcId)
    local history=E.Walkthrough:Run(g)
    if not k or p.kills[k] or not history.localKills or not history.localKills[i] then return end
    p.kills[k]=E.Now()
    p.last=k
    E:FireEvent("TRIP_RUN_CHANGED")
end
function R:Return(p,solo)
    if not valid(p) or E.Walkthrough:CurrentInstance() then return false end
    if p.pin and not solo and E.MyPins and E.MyPins.target then return false end
    local c=AetherGuideCharDB
    local t=c.connectedTrip
    -- Release only this exact run before notifying PAUSE_CHANGED listeners.
    -- A repeated click cannot clear the next plan that takes its place.
    c.tripRunNote=nil
    self.live,self.destination=nil,nil
    if t and solo then
        if t.pin and not T:Back(t) then c.tripRunNote=p;return false end
        if not T:Finish(t,true) then c.tripRunNote=p;return false end
    elseif not t then E:SetPaused(false)
    elseif t.pin then T:Point(t) end
    if not E:IsPaused() then E:SetWaypoint((E:GetActiveStep())) end
    refresh()
    return true
end
function R:Rows(row,open)
    local p=self:Note()
    if p then row("Review interrupted run",function() open("tripRecover") end) end
end
E.ActivityPages.tripRecover=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Journey plans",function() open("trip") end)
    local p=R:Note()
    if not p or not T:Available() then row("No checkpoint available.");return end
    local function action(fn)
        return function()
            if R:Note()~=p or not T:Available() or not fn() then E:Print(E.L["Recheck the run and your saved chapter."]) end
            open(R:Note() and "tripRecover" or "trip")
        end
    end
    E.DungeonData:Extras(true)
    local g=E:GetGuide(p.guide)
    row((g and (g.dungeon or g.title) or p.guide).."   /   "..(p.stage or "Recheck entry"))
    row(p.chapter.."   /   Step "..tostring(p.index).."   /   "..(p.pin and "Personal pin paused" or p.trip and "Detour paused" or "Campaign paused"))
    row("Personal history for this plan. Recheck the current instance, reset and group.")
    local nextBoss
    local optional=T.expedition and T.expedition.Optional(g) or {}
    for i,b in ipairs(g and g.bosses or {}) do
        local killed=p.kills[tonumber(b.npcId)]
        if not killed and not optional[i] and not nextBoss then nextBoss=i end
        row((killed and "Observed   /   " or "Unverified   /   ")..(optional[i] and "Optional   /   " or "")..b.name)
        if tonumber(b.npcId)==p.last and b.where then row("Last encounter area   /   "..b.where) end
    end
    if nextBoss then
        local cue=T.boss:Action(g,nextBoss,E.DungeonData:Role(),false)
        if cue then row("Before the next attempt   /   "..cue) end
    end
    if not valid(p) then
        row("Return point changed. Keep the current guide and review manually.")
        row("Discard stale checkpoint",action(function()
            if valid(p) then return false end
            R.live,R.destination=nil,nil;AetherGuideCharDB.tripRunNote=nil;refresh();return true
        end))
        return
    end
    if g then
        row("Review current quests and role",function()
            if valid(p) then T.run={g=g,owner=AetherGuideCharDB,fare=0,training=0};open("tripRun") end
        end)
    end
    if E.Walkthrough:CurrentInstance() then
        if R:Inside(p) then
            if not R.live then row("Confirm current visit",action(function() return R:Join(p) end))
            else row("Local encounter updates active") end
        else row("Different or uncertain instance. No personal carryover.") end
        row("Regroup at a verified landmark or leave when safe.")
    else
        if R.destination==p then
            row("Stop entrance guidance",action(function() R.destination=nil;refresh();return true end))
        elseif g and g.entrance and not E:IsHardcoreProfile() then
            row("Point to the outside entrance",action(function() return R:Point(p) end))
        else row("Check the entrance and route manually. No interior direction assumed.") end
        if p.trip then row("Return to paused activity",action(function() return R:Return(p,false) end)) end
        row("Resume leveling directly",action(function() return R:Return(p,true) end))
    end
end
E:RegisterCallback("WALKTHROUGH_BOSS_DOWN",function(g,i) R:Record(g,i) end)
local function reset() R:Interrupt("Connection or roster changed. Reconfirm the visit.") end
E:OnGameEvent("GROUP_ROSTER_UPDATE","TripRecovery",reset)
E:OnGameEvent("UNIT_CONNECTION","TripRecovery",reset)
E:OnGameEvent("PLAYER_ENTERING_WORLD","TripRecovery",reset)
E:OnGameEvent("PLAYER_LOGOUT","TripRecovery",reset)
E:OnGameEvent("PLAYER_DEAD","TripRecovery",function() R:Interrupt("Attempt interrupted. Check the group and profile restrictions.") end)
E:OnGameEvent("ENCOUNTER_END","TripRecovery",function(_,_,_,_,_,success)
    if E.Plain(success)==0 then R:Interrupt("Attempt failed. Review the next mechanic together.") end
end)
