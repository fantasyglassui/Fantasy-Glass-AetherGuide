-- Read the matching authored loop, without selecting the profession guide.
local E=AetherGuide
local T=E.ConnectedTrip
local W={}
T.workshop=W
local function int(n,lo,hi)
    return type(n)=="number" and n%1==0 and n>=lo and n<=hi
end
local function coord(s)
    return s and int(s.zoneMapId,1,99999) and type(s.x)=="number" and type(s.y)=="number"
        and s.x>=0 and s.x<=100 and s.y>=0 and s.y<=100
end
local function stage(g,name,skill,chosen)
    for last,s in ipairs(g.steps or {}) do
        local target=s.skillTarget
        if s.action=="GATHER_LOOP" and s.skillName==name and int(target,1,300)
            and ((chosen and target==chosen) or (not chosen and target>skill)) then
            if not int(s.loopStart,1,last) or last-s.loopStart>40 then return end
            local stops={}
            for i=s.loopStart,last do
                local a=g.steps[i]
                if not coord(a) or a.skillName~=name or a.zoneMapId~=s.zoneMapId
                    or (i~=last and (a.action~="TRAVEL" or a.stageTarget~=target)) then return end
                stops[#stops+1]={map=a.zoneMapId,x=a.x,y=a.y}
            end
            return target,stops
        end
    end
end
function W:Plan(name,t)
    if not T:Available() or (name~="Mining" and name~="Herbalism") then return end
    local c=AetherGuideCharDB
    local key,g,i=T:Anchor()
    if not key or c.connectedTrip~=t or (t and not T:Owns(t)) then return end
    if not t and (E:IsPaused() or E.MyPins and E.MyPins.target) then return end
    local saved=t and t.skill
    if t and (type(saved)~="table" or saved.name~=name or not int(saved.target,1,300)
        or not int(saved.index,1,41) or type(saved.quiet)~="table") then return end
    local side=UnitFactionGroup and E.Plain(UnitFactionGroup("player"))
    if side~="Alliance" and side~="Horde" then return end
    local id="professions_"..name:lower().."_"..side:lower()
    if not E:GetGuide(id) and E.LoadAdaptivePack then E:LoadAdaptivePack("AetherGuide_Professions") end
    local guide=E:GetGuide(id)
    if not guide then return end
    local skill=E.Branches:GetProfessionSkill(name)
    local cap=E.Branches:GetProfessionCap(name)
    local valid=int(skill,1,300)
    local target,stops=stage(guide,name,valid and skill or 0,saved and saved.target)
    if not target or (saved and (saved.index>#stops or saved.id~=id)) then return end
    local slots=E.Bags and E.Bags:FreeSlots()
    local pick=name=="Mining" and E.CampaignReadiness.Carried(2901)
    local capLow=int(cap,1,300) and cap<target
    local ok=valid and int(slots,1,999) and (name~="Mining" or (pick and pick>0)) and not capLow
    local idx=saved and saved.index or 1
    local p=T:Supply(t)
    local ready=valid and skill>=target
    local signature={key,id,target,idx,tostring(skill),tostring(cap),tostring(slots),tostring(pick),p and p.key or "-"}
    for n,point in ipairs(stops) do
        signature[#signature+1]=table.concat({point.map,point.x,point.y,tostring(saved and saved.quiet[n])},"/")
    end
    return {name=name,id=id,skill=valid and skill or nil,cap=cap,target=target,slots=slots,pick=pick,
        allowed=ok and not ready and not (t and t.pin),complete=ready,capLow=capLow,stops=stops,index=idx,
        key=table.concat(signature,"|"),owner=c,trip=t,chapter=g.title,step=i,supply=p,anchor=key}
end
function W:Start(p)
    if not p or p.trip or p.owner~=AetherGuideCharDB then return false end
    local f=self:Plan(p.name)
    if not f or not f.allowed or f.key~=p.key then return false end
    local s={name=f.name,id=f.id,index=1,quiet={},target=f.target}
    if f.supply then return T:Start(f.supply,s) end
    f.owner.connectedTrip={v=1,anchor=f.anchor,project="",skill=s}
    E:SetPaused(true)
    return true
end
function W:Next(p)
    local s=p.trip.skill
    for d=1,#p.stops-1 do
        local i=1+(p.index+d-1)%#p.stops
        if not s.quiet[i] then return i end
    end
end
function W:Move(p,quiet)
    if T:RunHeld() then return false end
    if not p or not p.trip or p.owner~=AetherGuideCharDB then return false end
    local f=self:Plan(p.name,p.trip)
    if not f or f.key~=p.key or not f.allowed then return false end
    if T.town then local _,due=T.town.Timer(p.trip);if due then return false end end
    local i=self:Next(f)
    if not i then return false end
    local s=p.trip.skill
    if quiet then s.quiet[p.index]=true end
    s.index=i
    return true
end
function W:Reached(t)
    local p=type(t.skill)=="table" and self:Plan(t.skill.name,t)
    return p and p.complete
end
function W:Text(p)
    if not p.skill then return "Verify "..p.name.." skill with your trainer." end
    if p.complete then return "Skill target reached. Check project stock separately." end
    if p.capLow then return "Train the next rank first. Current cap "..p.cap.."." end
    if p.name=="Mining" and not (p.pick and p.pick>0) then return "Check your bags for a Mining Pick (#2901)." end
    if not p.slots then return "Bag capacity unknown." end
    if p.slots==0 then return "No general bag space. Check partial stacks or free a slot." end
    return "Review terrain and local hazards. Resource spawns are uncertain."
end
local function where(a) return ("Map %d   /   %.1f, %.1f"):format(a.map,a.x,a.y) end
function W:Rows(row,open,action)
    local t=AetherGuideCharDB.connectedTrip
    if t and (not T:Owns(t) or type(t.skill)~="table") then return end
    local name=t and t.skill.name or self.name
    local p=self:Plan(name,t)
    if not p then row("No supported circuit available. Check your chapter, skill and profession pack.");return end
    row(p.name.."   /   "..(p.skill or "?").." of "..p.target.."   /   "..#p.stops.." stops")
    row("Return   /   "..p.chapter.."   /   Step "..p.step)
    row("Skill cap   /   "..(p.cap or "Verify with trainer").."   /   General slots free  "..(p.slots or "?"))
    if name=="Mining" then row("Mining Pick   /   "..(p.pick and p.pick>0 and "Carried" or "Unconfirmed")) end
    row(self:Text(p))
    if p.supply then row("Project shortage   /   "..p.supply.missing.." items") end
    if t and t.pin then row("Circuit paused for your pin. Return to gathering first.");return end
    if t then
        local timer,due
        if T.town then timer,due=T.town.Timer(t) end
        if timer then row(timer) end
        row("Stop "..p.index.."   /   "..where(p.stops[p.index]))
        local nxt=self:Next(p)
        if p.allowed and nxt and not due then
            row("Next stop "..nxt.."   /   "..where(p.stops[nxt]))
            local a=p.stops[nxt]
            local yards=E.MyPins and E.MyPins.Yards and E.MyPins:Yards({mapId=a.map,x=a.x/100,y=a.y/100})
            row(yards and ("Straight line from here   /   "..math.floor(yards+0.5).." yd. Check terrain.")
                or "Walking distance unknown. Verify the route from here.")
            row("Continue to stop "..nxt,action(function() return W:Move(p,false) end,"tripSkills"))
            row("Skip this quiet area for the trip",action(function() return W:Move(p,true) end,"tripSkills"))
        elseif not nxt then row("Last available area. Continue here or return.") end
    elseif p.allowed then
        row("Start "..name.." session",action(function() return W:Start(p) end))
    end
    row("Authored circuit   /   Review each leg before moving")
    for n,a in ipairs(p.stops) do
        row(n.."   "..where(a)..(t and t.skill.quiet[n] and "   /   Quiet" or ""))
    end
end
