-- A single character-owned pause. Bag counts and partner reports are never persisted.
local E=AetherGuide
local T={}
E.ConnectedTrip=T

function T:RunHeld()
    return self.recovery and self.recovery:Note()~=nil
end
function T:Available()
    return AetherGuideCharDB and not E.saveBlocked and not E.FoundationRecovery.closed
        and not E.publishingStep and not E.reviewGuide and not (InCombatLockdown and InCombatLockdown())
end
local function whole(n)
    return type(n)=="number" and n>=0 and n<10000000000 and n%1==0
end
local function signature(p)
    local a={tostring(p.c.craftProjects.current),tostring(p.project.name)}
    for _,l in ipairs(p.project.items) do
        if type(l)~="table" or not whole(l.id) or not whole(l.count) then return end
        a[#a+1]=l.id.."/"..l.count
    end
    return table.concat(a,"|")
end
function T:Anchor()
    if not self:Available() then return end
    local c=AetherGuideCharDB
    local s,i,g=E:GetActiveStep()
    if c.campaignRepair or E.ClassProgression:Trip() or E.CampaignJourney.pending or E.JourneyState:IsOnHold()
        or not g or not s or not E.CampaignJourney:Managed(g) or g.steps[i]~=s
        or not E.JourneyState:CheckResume(g) then return end
    local p=E.LevelingProfiles:Current()
    return table.concat({g.id,i,E:StableStepIdentity(s),E.Branches:PathKey(g),p.name,p.base},"|"),g,i
end
local function ownedAnchor(t)
    if type(t)~="table" or t.v~=1 or type(t.anchor)~="string" or type(t.project)~="string"
        or not AetherGuideCharDB or AetherGuideCharDB.connectedTrip~=t or not E:IsPaused() then return end
    local key,g,i=T:Anchor()
    if key==t.anchor then return g,i end
end
function T:Owns(t)
    return ownedAnchor(t)~=nil
end
local function supplies(t)
    if t and (t.outing or t.supplied) then return end
    local p=E.CampaignReadiness:Supply(t)
    if p and (not t or signature(p)==t.project) then return p end
end
-- Views share a single ownership check. Never reuse a view for an action.
function T:ReadTrip(t)
    local g,i=ownedAnchor(t)
    if g then return g,i,supplies(t) end
end
function T:Supply(t)
    if not self:Available() or (t and not self:Owns(t)) or AetherGuideCharDB.connectedTrip~=t then return end
    return supplies(t)
end
function T:Start(preview,skill)
    if T.recovery and T.recovery:Note() then return false end
    local p=self:Supply()
    local key=self:Anchor()
    if not p or not key or not preview or (p.missing==0 and not skill) or p.key~=preview.key or p.c~=preview.c
        or p.g~=preview.g or p.project~=preview.project or (E.MyPins and E.MyPins.target) then return false end
    p.c.connectedTrip={v=1,anchor=key,project=signature(p),skill=skill}
    E:SetPaused(true)
    return true
end
local function clearTarget()
    if T.target and E.MyPins and E.MyPins.target==T.target then E.MyPins:Stop() end
    T.target=nil
end
local function validPin(p)
    return type(p)=="table" and whole(p.mapId) and p.mapId>0 and type(p.x)=="number" and type(p.y)=="number"
        and p.x>=0 and p.x<=1 and p.y>=0 and p.y<=1
end
local function pins()
    local a=AetherGuideDB and AetherGuideDB.myPins
    return type(a)=="table" and a or {}
end
function T:Back(t)
    if self:RunHeld() then return false end
    if not self:Owns(t) or not t.pin then return false end
    clearTarget()
    t.pin=nil
    return true
end
function T:Visit(t,n,expected)
    if self:RunHeld() then return false end
    local p=pins()[n]
    if not self:Owns(t) or t.pin or t.supplied or not validPin(p) or p~=expected then return false end
    t.pin={mapId=p.mapId,x=p.x,y=p.y}
    if not self:Point(t) then t.pin=nil;return false end
    return true
end
function T:Point(t)
    if T.recovery and T.recovery:Note() then return false end
    if not self:Owns(t) or not validPin(t.pin) or not E.MyPins or E.MyPins.target then return false end
    local saved=t.pin
    for _,p in ipairs(pins()) do
        if validPin(p) and saved.mapId==p.mapId and saved.x==p.x and saved.y==p.y then
            local function arrived()
                if t.pin==saved and T:Back(t) then
                    E:Print(E.L["At your pin. Gathering is active again."])
                    E.CampaignJourney:Refresh()
                end
            end
            if E.MyPins:PointAt(p.mapId,p.x,p.y,E.MyPins.Name(p),{onArrive=arrived}) then
                self.target=E.MyPins.target
                return true
            end
        end
    end
    return false
end
-- Explicitly close a gathering-only project while keeping its chapter paused.
-- This is a receipt for materials personally received, never a craft or quest.
function T:Supplied(t)
    local c=AetherGuideCharDB
    local store=c and c.craftProjects
    local p=type(store)=="table" and type(store.list)=="table" and store.list[tonumber(store.current)]
    return t and whole(t.supplied) and type(p)=="table" and p.done==t.supplied and type(p.items)=="table"
        and signature({c=c,project=p})==t.project
end
function T:CloseGathering(t,preview)
    if not t or not preview or self:RunHeld() or t.pin or t.skill or t.outing or t.supplied then return false end
    local p=self:Supply(t)
    if not p or p.missing~=0 or p.project~=preview.project or p.key~=preview.key
        or p.c.craftProjects.list[tonumber(p.c.craftProjects.current)]~=p.project then return false end
    local at=E.Now()
    if not whole(at) then return false end
    p.project.done,t.supplied=at,at
    E.CraftProjects.Changed()
    E.CampaignJourney:Refresh()
    return true
end
function T:Finish(t,cancel)
    if self:RunHeld() then return false end
    if not self:Owns(t) or t.pin then return false end
    local p=self:Supply(t)
    if not cancel then
        if t.skill then
            if not self.workshop or not self.workshop:Reached(t) then return false end
        elseif not self:Supplied(t) and (not p or p.missing~=0) then return false end
    end
    clearTarget()
    AetherGuideCharDB.connectedTrip=nil
    E:SetPaused(false)
    return true
end
-- Discarding a damaged or stale return never resumes a different chapter.
function T:Forget(t)
    if self:RunHeld() then return false end
    if not self:Available() or AetherGuideCharDB.connectedTrip~=t or self:Owns(t) then return false end
    clearTarget()
    AetherGuideCharDB.connectedTrip=nil
    return true
end
function T:Reserve(amount)
    if not self:Available() or not whole(amount) then return false end
    AetherGuideCharDB.tripSavings=amount>0 and amount or nil
    return true
end
function T:Budget(fare,training)
    if not self:Available() or not whole(fare) or not whole(training) or not GetMoney then return end
    local ok,money=pcall(GetMoney)
    money=ok and E.Plain(money)
    local goal=AetherGuideCharDB.tripSavings or 0
    if not whole(money) or not whole(goal) then return end
    local account=E.Accounting and E.Accounting.Reserve() or 0
    if not whole(account) then return end
    local named=0
    if self.funds then named=self.funds:Total() end
    if not whole(named) then return end
    goal=math.max(goal,account,named)
    local free=math.max(0,money-goal)
    local total=fare+training
    return {money=money,goal=goal,free=free,total=total,short=math.max(0,total-free),
        reserveUsed=math.min(goal,money,math.max(0,total-free)),unfunded=math.max(0,total-money)}
end
function T:Compare(name,fare,training)
    if not self:Available() or not E.DungeonData or not whole(fare) or not whole(training) then return false end
    E.DungeonData:Extras(true)
    local g=E.DungeonData:GuideFor(name)
    if not g then return false end
    self.run={g=g,fare=fare,training=training,owner=AetherGuideCharDB}
    return true
end
local function restore()
    local t=AetherGuideCharDB and AetherGuideCharDB.connectedTrip
    if T.recovery and T.recovery:Note() then return end
    if T:Owns(t) and t.pin and not T.target then T:Point(t) end
end
E:RegisterCallback("ENGINE_READY",restore)
E:OnGameEvent("PLAYER_REGEN_ENABLED","ConnectedTrip",restore)
E:RegisterCallback("PAUSE_CHANGED",function()
    if AetherGuideCharDB and not E:IsPaused() and not E.saveBlocked then
        clearTarget()
        AetherGuideCharDB.connectedTrip=nil
    end
end)
E:RegisterCallback("STEP_CHANGED",function()
    if T.target and not T:Owns(AetherGuideCharDB and AetherGuideCharDB.connectedTrip) then clearTarget() end
end)
E:OnGameEvent("PLAYER_LOGOUT","ConnectedTrip",function() T.run=nil;clearTarget() end)

-- Project order is the default. An explicit Workshop owner has exclusive access.
-- Show the effect of a quantity change before changing a manual reserve.
-- Build only for the current read. A trade, craft or edit between a
-- preview and a click must be visible even before BAG_UPDATE_DELAYED.
function T:Claims(only,focus)
    local store=AetherGuideCharDB and AetherGuideCharDB.craftProjects
    if type(store)~="table" or type(store.list)~="table" then return end
    local claims={items={},owners={},prior=focus and {},sameName=focus and {},alloc=type(store.alloc)=="table" and store.alloc or {}}
    -- A single-project review needs only earlier totals, not a table
    -- per project line. Continue to check later owners of exclusive stock.
    local before=true
    for i,p in ipairs(store.list) do
        if p==focus then before=false end
        if type(p)=="table" and not p.done then
            if type(p.name)=="string" then claims.owners[p.name]=true end
            if before and type(p.items)=="table" then
                for _,it in ipairs(p.items) do
                    if type(it)=="table" and whole(it.id) and (not only or only==it.id)
                        and whole(it.count) and it.count>0 then
                        if focus then
                            claims.prior[it.id]=(claims.prior[it.id] or 0)+it.count
                            if p.name==focus.name then
                                claims.sameName[it.id]=(claims.sameName[it.id] or 0)+it.count
                            end
                        else
                            local rows=claims.items[it.id]
                            if not rows then rows={};claims.items[it.id]=rows end
                            local row=rows[#rows]
                            if not row or row.index~=i then
                                row={project=p,index=i,need=0}
                                rows[#rows+1]=row
                            end
                            row.need=row.need+it.count
                        end
                    end
                end
            end
        end
    end
    return claims
end
function T:ClaimOwner(claims,id)
    local owner=claims.alloc[id]
    if claims.owners[owner] then return owner end
end
function T:ProjectReady(claims,project,id,free)
    local owner=self:ClaimOwner(claims,id)
    if owner and owner~=project.name then return 0 end
    local totals=owner and claims.sameName or claims.prior
    return math.max(0,free-(totals[id] or 0))
end
function T:Allocation(id,carried,locked,claims)
    claims=claims or self:Claims(id)
    if not claims then return {} end
    local rows=claims.items[id] or {}
    local owner=self:ClaimOwner(claims,id)
    local free=math.max(0,carried-locked)
    for _,row in ipairs(rows) do
        local n=(owner and owner~=row.project.name) and 0 or free
        row.ready,row.assigned=n,math.min(row.need,n)
        free=free-row.assigned
    end
    return rows
end
function T:LockPreview(id,n)
    if not self:Available() or not whole(id) or id==0 or not whole(n) then return end
    local p=self:Supply(AetherGuideCharDB.connectedTrip)
    if not p then return end
    for _,v in ipairs(p.lines) do
        if v.id==id and n<=v.carried then
            local before=self:Allocation(id,v.carried,v.locked)
            local after=self:Allocation(id,v.carried,n)
            local key={p.key,n}
            for i,a in ipairs(after) do
                a.old=before[i].assigned
                key[#key+1]=table.concat({a.index,tostring(a.project.name),a.need,a.old,a.assigned},"/")
            end
            return {key=table.concat(key,"|"),id=id,quantity=n,old=v.locked,rows=after,owner=p.c}
        end
    end
end
function T:ApplyLock(preview)
    if not preview or self.pending~=preview or preview.owner~=AetherGuideCharDB then return false end
    self.pending=nil
    local fresh=self:LockPreview(preview.id,preview.quantity)
    if not fresh or preview.key~=fresh.key then return false end
    local c=preview.owner
    c.craftReserves=c.craftReserves or {}
    c.craftReserves[tostring(fresh.id)]=nil
    c.craftReserves[fresh.id]=fresh.quantity>0 and fresh.quantity or nil
    E:FireEvent("CRAFT_PROJECTS_CHANGED")
    return true
end
