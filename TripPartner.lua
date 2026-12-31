-- A proposal is a shared note, never a step instruction. Both players must opt in.
local E=AetherGuide
local T,GA=E.ConnectedTrip,E.GroupAdventure
local P={seen={}}
T.partner=P
local function clock()
    local n=GetServerTime and E.Plain(GetServerTime())
    if type(n)=="number" and n>0 and n%1==0 then return n end
end
local function peer()
    if not GA or E:GetSetting("groupAdventureShare")~=true or not GetNumGroupMembers
        or E.Plain(GetNumGroupMembers())~=2 or not IsInRaid or E.Plain(IsInRaid())~=false
        or not UnitIsConnected or E.Plain(UnitIsConnected("party1"))~=true or not UnitGUID then return end
    local id=E.Plain(UnitGUID("party1"))
    if type(id)=="string" and id~="" then return id end
end
-- Display the same audience used for delivery. Never put character IDs,
-- quest histories, balances or positions in the manual chat suggestion.
function P:Audience()
    if not UnitName then return end
    local name,realm=UnitName("party1")
    name,realm=E.Plain(name),E.Plain(realm)
    if type(name)~="string" or name=="" or name:find("[%c|]") then return end
    if type(realm)=="string" and realm~="" and not realm:find("[%c|]") then return name.."-"..realm end
    return name
end
function P:Compatible()
    local name=self:Audience()
    local m=GA and GA.members and name and GA.members[name]
    return not (m and m.reads and m.reads<2)
end
function P:ProtocolChanged(sender,reads)
    if reads<2 and E.Party and E.Party:InGroup(sender)=="party1" and self.session then
        if self.plan and T.safety then T.safety:Disconnected() end
        self:Reset()
    end
end
local function clean(s)
    return type(s)=="string" and #s>0 and #s<=40 and s:find("%S") and not s:find("[%c|^]")
end
local function changed()
    E:FireEvent("TRIP_PARTNER_CHANGED")
end
local function held(q)
    return type(q)=="number" and q>0 and q<10000000 and q%1==0 and E.StepChecks
        and E.StepChecks.IsOnQuest and E.StepChecks.IsOnQuest(q)==true
end
local function watch(expiry)
    local now=clock()
    if C_Timer and C_Timer.After and now then
        C_Timer.After(math.max(1,expiry-now+1),function() P:Check();changed() end)
    end
end
function P:Manual(label)
    if label~=nil and not clean(label) then return end
    local text=label and ("Can we meet at "..label.."?") or "Where can we meet to catch up?"
    return text.." Let's check our own quest logs and both confirm before starting."
end
function P:Reset()
    local old=self.session
    self.draft=nil
    self.session=nil
    self.plan=nil
    if T.safety and not T.safety.hold then T.safety:Clear() end
    if old then changed() end
end
function P:Enable()
    local id,now,key=peer(),clock(),T:Anchor()
    if not id or not now or not key or not self:Compatible() or (T.RunHeld and T:RunHeld()) then return false end
    self:Reset()
    if T.safety then T.safety:Clear();T.safety:Prepare() end
    self.session={id=id,from=now,untilAt=now+300,owner=AetherGuideCharDB}
    watch(self.session.untilAt)
    return true
end
-- Forecasting a step must never revoke, send or change a meeting.
function P:ReadyHere(p,quest)
    local s,now=self.session,clock()
    return p and p==self.plan and s and now and now>=s.from and now<s.untilAt and now<p.untilAt
        and s.owner==AetherGuideCharDB and s.id==peer() and self:Compatible() and T:Available()
        and p.anchor==T:Anchor() and held(quest or p.localReady)
end
function P:Check()
    local s,now=self.session,clock()
    if not s then return false end
    local current=peer()
    if not now or now<s.from or now>=s.untilAt or s.id~=current or s.owner~=AetherGuideCharDB or not self:Compatible() then
        if self.plan and s.id~=current and T.safety then T.safety:Disconnected() end
        self:Reset()
        return false
    end
    for key,expiry in pairs(self.seen) do if expiry<=now then self.seen[key]=nil end end
    local p=self.plan
    if p and (now>=p.untilAt or (T:Available() and (T:Anchor()~=p.anchor or
        (p.localReady and not held(p.localReady))))) then
        self.plan=nil
        if T.safety then T.safety:Clear() end
    end
    if self.draft and (self.draft.untilAt<=now or (T:Available() and self.draft.anchor~=T:Anchor())) then self.draft=nil end
    return true
end
local function send(kind,p)
    return GA:Send(kind,p.id.."^"..p.untilAt,true)
end
-- A meeting never grants the other group-sync categories. Recheck the
-- recipient and offer identity when the communications queue drains.
function P:Ticket(payload)
    local s,now=self.session,clock()
    if not s or not now or now<s.from or now>=s.untilAt or s.id~=peer() or s.owner~=AetherGuideCharDB or not self:Compatible() then return end
    local k,id,untilAt,tail=payload:match("^2%^([JBNDZ])%^%w+%^(%w+)%^(%d+)(.*)$")
    local p=self.plan
    if not k or not p or id~=p.id or tonumber(untilAt)~=p.untilAt or now>=p.untilAt then return end
    if k~="Z" and p.anchor~=T:Anchor() then return end
    if k=="J" then
        if p.state~="offered" or tail~="^"..p.label then return end
    elseif k=="D" then
        local q=tonumber(tail:match("^%^(%d+)$"))
        if p.state~="agreed" or p.localReady~=q or not held(q)
            or (T.safety and T.safety:Assess(q)) then return end
    elseif tail~="" then return
    elseif k=="B" and not p.acceptedHere then return
    elseif k=="N" and not p.confirmedHere then return end
    return s
end
function P:Draft(label)
    local key=T:Anchor()
    if not key or not self:Check() or self.plan or not clean(label) then return false end
    local n=clock()
    if not n then return false end
    self.draft={anchor=key,label=label,session=self.session,untilAt=math.min(n+120,self.session.untilAt)}
    watch(self.draft.untilAt)
    return true
end
function P:SendDraft(d)
    if not d or not self:Check() or self.session~=d.session or self.draft~=d or T:Anchor()~=d.anchor then return false end
    return self:Offer(d.label,d.untilAt)
end
function P:Seconds(p)
    local now=clock()
    return now and math.max(0,p.untilAt-now) or 0
end
function P:Ready(p,q)
    if not self:Check() or not p or p~=self.plan or p.state~="agreed" or p.anchor~=T:Anchor()
        or p.localReady or not held(q) or (p.remoteReady and p.remoteReady~=q) then return false end
    if T.safety and not T.safety:Guard(q) then return false end
    p.localReady=q
    if not GA:Send("D",p.id.."^"..p.untilAt.."^"..q,true) then p.localReady=nil;return false end
    changed()
    return true
end
function P:Status()
    if not self:Check() or not self.plan or self.plan.state~="agreed" then return end
    local p=self.plan
    local q=p.localReady or p.remoteReady
    if not q then return end
    if not T:Available() or not held(q) then return "Hold   /   Check your own quest #"..q end
    if T.safety and not T.safety:Guard(q) then
        local message=T.safety.hold
        self:Revoke()
        return message
    end
    if p.localReady==q and p.remoteReady==q then
        return "Both ready for #"..q.."   /   Verify the area together before starting."
    end
    return "Wait for your partner   /   1 of 2 ready for #"..q
end
function P:Offer(label,reviewedUntil)
    if not self:Check() or self.plan or not clean(label) then return false end
    local key=T:Anchor()
    if not key then return false end
    local n=clock()
    if not n then return false end
    local expiry=math.min(n+120,self.session.untilAt,reviewedUntil or n+120)
    if expiry<=n then return false end
    local p={state="offered",label=label,id=n.."z"..GA.NewId(),anchor=key,untilAt=expiry}
    self.plan=p
    if not GA:Send("J",p.id.."^"..p.untilAt.."^"..label,true) then self.plan=nil;return false end
    self.draft=nil
    watch(p.untilAt)
    self.seen[p.id]=p.untilAt
    return true
end
function P:Accept(p)
    if not self:Check() or not p or p~=self.plan or p.state~="received" or p.anchor~=T:Anchor() then return false end
    p.acceptedHere=true
    if not send("B",p) then p.acceptedHere=nil;return false end
    p.state="waiting"
    changed()
    return true
end
function P:Decline(p)
    if not p or not self:Check() or self.plan~=p then return false end
    local delivered=send("Z",p)
    self.plan=nil
    if T.safety then T.safety:Clear() end
    if not delivered then E:Print(E.L["Meeting ended locally. Confirm with your partner."]) end
    changed()
    return true
end
function P:Revoke()
    if self:Check() and self.plan then send("Z",self.plan) end
    self:Reset()
    return true
end
function P:Receive(kind,body,sender)
    if not self:Check() or not E.Party or E.Party:InGroup(sender)~="party1" or type(body)~="string" then return false end
    local id,expires,tail=body:match("^(%w+)%^(%d+)(.*)$")
    local now=clock()
    expires=tonumber(expires)
    if not now or not id or #id>32 or not expires or expires<=now or expires>now+120 then return false end
    local p=self.plan
    if kind=="Z" and tail=="" then
        self.seen[id]=expires
        if p and p.id==id and p.untilAt==expires then
            self.plan=nil
            if T.safety then T.safety:Clear() end
            changed()
        end
        return true
    end
    local key=T:Anchor()
    if not key then return false end
    if kind=="J" then
        local label=tail:match("^%^(.*)$")
        if p or self.seen[id] or not clean(label) or expires>self.session.untilAt then return false end
        self.seen[id]=expires
        self.plan={state="received",id=id,untilAt=expires,anchor=key,label=label}
        self.draft=nil
        watch(expires)
        changed()
        E:Print(E.L["Your partner suggested a meeting. Review it in Journey."])
        return true
    end
    if not p or p.id~=id or p.untilAt~=expires or p.anchor~=key then return false end
    if kind=="D" then
        local q=tonumber(tail:match("^%^(%d+)$"))
        if p.state~="agreed" or p.remoteReady or not held(q) or (p.localReady and p.localReady~=q) then return false end
        if T.safety and not T.safety:Guard(q) then self:Revoke();return false end
        p.remoteReady=q
        changed()
        return true
    end
    if tail~="" then return false end
    if p.state=="offered" and kind=="B" then
        p.confirmedHere=true
        if not send("N",p) then p.confirmedHere=nil;return false end
        p.state="agreed"
    elseif p.state=="waiting" and kind=="N" then p.state="agreed"
    else return false end
    changed()
    E:Print(E.L["Meeting agreed. Keep your own quest and safety checks."])
    return true
end
if GA then
    for _,kind in ipairs({"J","B","N","Z","D"}) do
        local k=kind
        assert(not GA.MAX_BODY[k],"duplicate trip message")
        GA.MAX_BODY[k]=k=="J" and 90 or k=="D" and 56 or 46
        GA.KIND_PROTO[k]=2
        GA:Handle(k,function(body,_,sender) return P:Receive(k,body,sender) end)
    end
end
local function reset() P:Reset() end
E:OnGameEvent("QUEST_LOG_UPDATE","TripPartner",function()
    if P.plan and P.plan.localReady and T:Available() and not held(P.plan.localReady) then
        P:Revoke()
    end
end)
E:RegisterCallback("STEP_CHANGED",function()
    P.plan=nil;P.draft=nil
    if T.safety then T.safety:Clear() end
end)
E:RegisterCallback("SETTING_CHANGED",function(key) if key=="groupAdventureShare" then reset() end end)
E:OnGameEvent("UNIT_CONNECTION","TripPartner",function(_,unit)
    if unit and unit~="player" and unit~="party1" then return end
    if P.plan and T.safety then T.safety:Disconnected() end
    reset()
end)
E:OnGameEvent("GROUP_ROSTER_UPDATE","TripPartner",function() P:Check() end)
E:OnGameEvent("PLAYER_LOGOUT","TripPartner",reset)
E:OnGameEvent("PLAYER_ENTERING_WORLD","TripPartner",reset)
