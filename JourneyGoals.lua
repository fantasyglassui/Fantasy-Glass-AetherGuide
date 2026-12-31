-- One character owns the queue. Viewing a milestone never selects a guide.
local E=AetherGuide
local T=E.ConnectedTrip
local P={VISITS=8}
E.JourneyGoals=P

local function integer(n,max)
    return type(n)=="number" and n>=1 and n<=max and n%1==0
end
local function title(s)
    return type(s)=="string" and #s<=220 and s:find("%S") and not s:find("[%c|]")
end
function P.Level()
    return UnitLevel and tonumber(E.Plain(UnitLevel("player"))) or 0
end
function P.Side()
    local s=UnitFactionGroup and E.Plain(UnitFactionGroup("player"))
    if s=="Alliance" or s=="Horde" then return s end
end
local function valid(a)
    if type(a)~="table" or not title(a.name) then return false end
    local k=a.kind
    if k=="personal" or k=="practice" then return true end
    if k=="rank" then return integer(a.target,14) end
    if k=="worn" then return integer(a.id,9999999) end
    if k=="skill" then return title(a.skill) and #a.skill<=40 and integer(a.target,300) end
    if k=="free" or k=="money" then return integer(a.target,9999999999) end
    if not integer(a.id,9999999) then return false end
    if k=="standing" then return integer(a.target,8) and a.target>=2 end
    if k=="item" then return integer(a.target,9999) end
    if k=="intro" then return a.id<=12 and (a.side=="Horde" or a.side=="Alliance") end
    return k=="quest"
end
local states={saved=true,primary=true,paused=true,done=true}
function P:Book()
    local c=AetherGuideCharDB
    if not c then return end
    local a=c.journeyGoals
    if a==nil then return {rev=0,list={},v=1} end
    if type(a)~="table" or a.v~=1 or not integer(a.rev,99999999) or type(a.list)~="table" then return end
    local count,primary=0,nil
    for i,x in pairs(a.list) do
        if not integer(i,24) or not valid(x) or not states[x.state] then return end
        count=count+1
        if x.state=="primary" then
            if primary then return end
            primary=x
        elseif x.state=="done" and not title(x.proof) then return end
    end
    if count~=#a.list then return end
    return a,primary
end
local function save(a)
    a.rev=a.rev+1
    AetherGuideCharDB.journeyGoals=a
    P.preview=nil
    E:FireEvent("PLANS_CHANGED")
    return true
end
local function equal(a,b)
    if a.kind~=b.kind or a.id~=b.id or a.target~=b.target or a.skill~=b.skill or a.side~=b.side then return false end
    return a.id or a.target or a.name==b.name
end
function P:Preview(spec)
    if not T:Available() or not valid(spec) then return false end
    local a=self:Book()
    if not a then return false end
    local x,index=spec
    for i,y in ipairs(a.list) do
        if equal(spec,y) then x,index=y,i;break end
    end
    if not index and #a.list>=24 then E:Print(E.L["Goal list full. Retire a goal before adding another."]);return false end
    local c=AetherGuideCharDB
    self.preview={x=x,i=index,c=c,rev=a.rev,guide=c.activeGuideId,step=c.stepIndex,trip=c.connectedTrip,
        pin=c.connectedTrip and c.connectedTrip.pin,paused=E:IsPaused(),anchor=T:Anchor()}
    return true
end
function P:Current(p)
    if not p or self.preview~=p or not T:Available() or p.c~=AetherGuideCharDB then return end
    local a,main=self:Book()
    local c=p.c
    if not a or a.rev~=p.rev or (p.i and a.list[p.i]~=p.x) or p.guide~=c.activeGuideId or p.step~=c.stepIndex
        or p.trip~=c.connectedTrip or (p.trip and p.trip.pin~=p.pin) or p.paused~=E:IsPaused() or p.anchor~=T:Anchor() then return end
    return a,main
end
function P:Later()
    if not T:Available() or P.Level()<60 then return false end
    local a=self:Book()
    if not a or a.seen then return false end
    a.seen=true
    return save(a)
end
function P:Supplies(p,enabled)
    local a=self:Current(p)
    if not a or not p.i or p.x.kind~="quest" or p.x.id~=7848 or p.x.state=="done" then return false end
    p.x.potions=enabled and true or nil
    return save(a)
end
function P:Change(p,mode)
    local a,main=self:Current(p)
    if not a then return false end
    local x=p.x
    if mode=="retire" and p.i and x~=main and p.retire then
        table.remove(a.list,p.i)
        return save(a)
    end
    if x.state=="done" then return false end
    if mode=="done" and p.i then
        local text,met,manual=self:Evidence(x)
        if not (met or manual) then return false end
        x.proof=manual and "Player marked complete" or text
        x.finished=E.Now()
    elseif mode=="primary" then
        if P.Level()<60 or main==x then return false end
        if main then main.state="saved" end
        a.seen=true
    elseif mode=="paused" then
        if not p.i or x.state=="paused" then return false end
    elseif mode~="saved" or x.state=="saved" then return false end
    if not p.i then a.list[#a.list+1]=x end
    x.state=mode
    return save(a)
end
-- Only pause a running, managed chapter on explicit request. Never take
-- ownership of a class detour, another pause or a gathering trip.
function P:PauseChapter()
    local a,main=self:Book()
    if not main or not T:Available() or E:IsPaused() or AetherGuideCharDB.connectedTrip then return false end
    local key=T:Anchor()
    if not key or (E.MyPins and E.MyPins.target) then return false end
    a.returnKey=key
    E:SetPaused(true)
    return save(a)
end
function P:Resume()
    local a=self:Book()
    if not a or not a.returnKey or not T:Available() or not E:IsPaused() or AetherGuideCharDB.connectedTrip
        or a.returnKey~=T:Anchor() or (E.MyPins and E.MyPins.target) then return false end
    a.returnKey=nil
    save(a)
    E:SetPaused(false)
    return true
end
function P:Quest(q)
    local state=E.CampaignAudit:Evidence(q)
    if state=="done" then return "Hand-in confirmed   /   #"..q,true end
    if state=="failed" then return "Check failed quest #"..q.." before retrying." end
    if state=="verify" then return "Check quest log and completion history for #"..q end
    if state=="ready" then
        return q==7848 and "Return to Lothos Riftwaker. Verify your hand-in." or "Ready for hand-in   /   #"..q
    end
    if state=="held" then
        return q==7848 and "Confirm the Core Fragment stop with your Blackrock Depths group." or "Continue your objective for #"..q
    end
    if q==96550 and E.CampaignAudit:Evidence(92100)~="done" then return "Verify prerequisite #92100 before picking up #96550." end
    if E.CampaignAudit:Hidden() then return "Check eligibility for #"..q end
    return q==7848 and "Check eligibility with Lothos Riftwaker before traveling." or "Check eligibility for #"..q
end
function P:Evidence(x)
    if x.state=="done" then return x.proof,true end
    local k,n=x.kind
    if k=="quest" then return self:Quest(x.id) end
    if k=="rank" or k=="worn" then return self.agenda:Progress(x) end
    if k=="money" or k=="free" then
        local b=T:Budget(0,0)
        if not b then return "Check your purse and protected savings." end
        local amount=b[k]
        return (k=="free" and "Spendable " or "On hand ")..E.Workshop.Money(amount).." of "..E.Workshop.Money(x.target),amount>=x.target
    elseif k=="item" then
        n=E.CampaignReadiness.Carried(x.id)
    elseif k=="skill" then
        n=E.Branches:GetProfessionSkill(x.skill)
    elseif k=="standing" then
        local rep=E.RepProgress.Read(x.id)
        n=rep and rep.standing
    else
        return "Personal milestone. Confirm it yourself when finished.",false,true
    end
    if type(n)~="number" then return "Current progress unknown. Check again later." end
    local what=k=="standing" and "Standing " or k=="skill" and "Skill " or "In bags "
    return what..n.." of "..x.target,n>=x.target
end
function P:Introduction()
    local side=self.Side()
    if side and T:Available() then
        E:LoadEndgame()
        local g=E:GetGuide("endgame_"..side:lower().."_fresh_60")
        if g and g.faction==side and g.purpose=="plan" then return g end
    end
end
