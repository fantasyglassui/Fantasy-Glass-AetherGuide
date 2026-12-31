-- Read the stricter authored requirements without selecting that guide.
-- Only local observations can withdraw local readiness. No health or
-- location data is sent to the partner.
local E=AetherGuide
local T=E.ConnectedTrip
local S={}
T.safety=S
local function read(fn,...)
    if not fn then return end
    local ok,x=pcall(fn,...)
    if ok then return E.Plain(x) end
end
local function strict()
    local p=E.LevelingProfiles:Current()
    return p.hardcore or (E.IsHardcoreProfile and E:IsHardcoreProfile()) or false
end
function S:Prepare()
    if not strict() or not T:Available() then return end
    if E.LoadCampaignFamily then E:LoadCampaignFamily("hardcoreduo") end
    self.rule=nil
end
function S:Rule(q)
    local side=read(UnitFactionGroup,"player")
    local revision=E.registryRevision
    local old=self.rule
    if old and old.q==q and old.side==side and old.rev==revision then return old end
    if not side or not E.IsCampaignFamilyLoaded or not E:IsCampaignFamilyLoaded("hardcoreduo") then return end
    local r={q=q,rev=revision,side=side}
    local keys={}
    for key,g in pairs(E:GetAllGuides()) do
        if key:match("^hardcoreduo_") and (g.faction==side or g.faction=="Both") then keys[#keys+1]=key end
    end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local g=E:GetGuide(key)
        for _,s in ipairs(g.steps or {}) do
            if s.questId==q and (s.action=="ACCEPT" or s.action=="COMPLETE") then
                r.found=true
                r.level=math.max(r.level or 0,tonumber(s.minLevel) or 0)
                r.size=math.max(r.size or 0,tonumber(s.groupSize) or 0)
                if s.warn and (not r.warn or s.action=="COMPLETE") then r.warn=s.warn end
            end
        end
    end
    self.rule=r
    return r
end
local function position(unit)
    if not UnitPosition then return end
    local ok,y,x,_,map=pcall(UnitPosition,unit)
    if not ok then return end
    y,x,map=E.Plain(y),E.Plain(x),E.Plain(map)
    if type(y)=="number" and type(x)=="number" and type(map)=="number" and map>=0
        and y==y and x==x and math.abs(x)<1000000 and math.abs(y)<1000000 then return x,y,map end
end
function S:Vitals()
    local buddy=E.BuddyCheck or {}
    for _,unit in ipairs({"player","party1"}) do
        local dead=read(UnitIsDeadOrGhost,unit)
        local hp,max=read(UnitHealth,unit),read(UnitHealthMax,unit)
        if dead or (type(hp)=="number" and hp<=0) then return "Stop the shared leg. A player is down." end
        if dead~=false or type(hp)~="number" or type(max)~="number" or not (hp>0 and max>=hp) then
            return "Wait for verified health from both players."
        end
        if hp/max<(buddy.HURT or 0.5) then return "Regroup and recover health first." end
    end
    local x,y,map=position("player")
    local a,b,other=position("party1")
    if not x or not a then return "Partner position unknown. Confirm the meeting point." end
    if map~=other or (x-a)^2+(y-b)^2>(buddy.FAR or 100)^2 then return "Regroup at a confirmed landmark before continuing." end
end
function S:Assess(q)
    if not strict() then return end
    if not T:Available() then return "Hold until the area and party can be checked." end
    if q then
        local r=self:Rule(q)
        if not r or not r.found then return "No matching Hardcore Duo step. Keep the current task." end
        if r.level>0 then
            for _,unit in ipairs({"player","party1"}) do
                local level=read(UnitLevel,unit)
                if type(level)~="number" or not (level>=r.level) then
                    return "Hardcore Duo requires level "..r.level.." on both characters for #"..q..".",r.warn
                end
            end
        end
        if r.size>2 then return "This step calls for "..r.size.." players. Hold the duo plan.",r.warn end
        return self:Vitals(),r.warn
    end
    return self:Vitals()
end
-- A manually selected escort can be absent from the safer family.
-- Never use a partner report to fill that gap or supply local completion.
function S:Escort(step,profile)
    if not step or not step.questId or not profile or not (profile.hardcore and profile.duo) then return end
    local note=type(step.note)=="string" and step.note:lower() or ""
    if not (step.escort or step.action=="ESCORT" or note:find("escort",1,true)) then return end
    local r=self:Rule(step.questId)
    if not r or not r.found then
        return "Unverified Hardcore Duo escort #"..step.questId..". Hold and review the route together."
    end
    local p=T.partner and T.partner.plan
    if not p or p.state~="agreed" or p.localReady~=step.questId or p.remoteReady~=step.questId then
        return "Wait for both players to confirm this escort."
    end
    if self.hold then return self.hold end
    if not T.partner:ReadyHere(p) then return "Check the meeting again." end
    return self:Assess(step.questId)
end
function S:Clear()
    self.hold=nil
    self.warning=nil
    self.landmark=nil
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
end
function S:Stop(reason)
    local p=T.partner.plan
    self.hold=reason
    self.landmark=reason and p and p.state=="agreed" and p.label or nil
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
end
function S:Guard(q)
    local reason,warning=self:Assess(q)
    self.warning=warning
    self:Stop(reason)
    return not reason
end
function S:Recheck()
    local p=T.partner.plan
    if not p or not strict() then return end
    local q=p.localReady or p.remoteReady
    if not q then return end
    -- A dropped readiness is final for this offer. Recovery requires a new
    -- agreement, even if the two players move back together immediately.
    local reason=self:Vitals()
    if not reason and T:Available() then reason=self:Assess(q) end
    if reason then
        self:Stop(reason)
        T.partner:Revoke()
        E:FireEvent("TRIP_PARTNER_CHANGED")
    end
end
local function check() S:Recheck() end
E:OnGameEvent("UNIT_HEALTH","TripSafety",function(_,unit) if unit=="player" or unit=="party1" then check() end end)
E:OnGameEvent("UNIT_FLAGS","TripSafety",check)
E:OnGameEvent("PLAYER_REGEN_ENABLED","TripSafety",check)
function S:Disconnected()
    if strict() then self:Stop("Party connection changed. Agree on a new meeting point.") end
end
E:RegisterCallback("STEP_CHANGED",function() S:Clear() end)
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("tripSafety",1,function() return T.partner.plan~=nil and strict() end,check)
end
