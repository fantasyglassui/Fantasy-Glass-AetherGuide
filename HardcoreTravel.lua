-- Advisory graph, never character movement. Unknown terrain is not a safe edge.
local E=AetherGuide
local H={}; E.HardcoreTravel=H
local L=E.L
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<1e8 end
local function valid(p) return type(p)=="table" and finite(p.cont) and finite(p.x) and finite(p.y) end
local function distance(a,b) if not valid(a) or not valid(b) or a.cont~=b.cont then return math.huge end; return ((a.x-b.x)^2+(a.y-b.y)^2)^.5 end
local function segmentDistance(a,b,p)
    if a.cont~=b.cont or a.cont~=p.cont then return math.huge,0 end
    local dx,dy=b.x-a.x,b.y-a.y; local len=dx*dx+dy*dy
    local t=len>0 and math.max(0,math.min(1,((p.x-a.x)*dx+(p.y-a.y)*dy)/len)) or 0
    return distance({cont=a.cont,x=a.x+t*dx,y=a.y+t*dy},p),t
end
function H:Data()
    local db=AetherGuideCharDB; if not db then return {nodes={},edges={},hazards={}} end
    if type(db.hardcoreTravel)~="table" then db.hardcoreTravel={} end
    local d=db.hardcoreTravel
    for _,k in ipairs({"nodes","edges","hazards"}) do if type(d[k])~="table" then d[k]={} end end
    return d
end
function H:ClearSegment(a,b,hazards)
    if not valid(a) or not valid(b) or a.cont~=b.cont then return false end
    for _,h in pairs(hazards or {}) do
        if valid(h) and finite(h.radius) and h.radius>0 and segmentDistance(a,b,h)<=h.radius then return false end
    end
    return true
end
-- Dijkstra on explicitly reviewed short walking segments or directed transport legs.
-- Connections to start and goal are limited to 15 yards (local approach, not terrain proof).
-- Risk is weighted before travel time; no guessed taxi mesh, boat or hearth shortcuts.
function H:Plan(start,goal,data,ctx)
    if not valid(start) or not valid(goal) then return nil,"position" end
    data=data or self:Data(); ctx=ctx or {}; local nodes={}; local adj={}
    for id,n in pairs(data.nodes or {}) do if type(id)=="string" and id:match("^[%w_-]+$") and valid(n) then nodes[id]=n; adj[id]={} end end
    local function edge(a,b,kind,cost,risk)
        if not adj[a] or not nodes[b] or not finite(cost) or cost<0 then return end
        adj[a][#adj[a]+1]={to=b,kind=kind,cost=cost+(risk or 0)*300,risk=risk or 0}
    end
    local S,G="@start","@goal"; nodes[S],nodes[G]=start,goal; adj[S],adj[G]={},{}
    local function walk(a,b,max)
        local d=distance(nodes[a],nodes[b]); if d<=max and self:ClearSegment(nodes[a],nodes[b],data.hazards) then edge(a,b,"walk",d/7,0) end
    end
    -- Local approach only. Suppress even close arrows when hazard intersects.
    walk(S,G,15)
    for id in pairs(nodes) do if id~=S and id~=G then walk(S,id,15); walk(id,G,15) end end
    for _,v in ipairs(data.edges or {}) do
        if type(v)=="table" and nodes[v.a] and nodes[v.b] and v.a~=S and v.a~=G and v.b~=S and v.b~=G then
            local a,b=nodes[v.a],nodes[v.b]; local risk=tonumber(v.risk) or 0
            if risk>=0 and risk<=2 and (ctx.allowCaution or risk==0) then
                if v.kind=="walk" and distance(a,b)<=250 and self:ClearSegment(a,b,data.hazards) then
                    local function directed(from,to)
                        local f,t=nodes[from],nodes[to]
                        edge(from,to,"walk",distance(f,t)/7,risk)
                        -- Rejoin a reviewed segment while already walking it. A narrow
                        -- 8-yard corridor avoids losing guidance halfway between nodes.
                        local ds,ts=segmentDistance(f,t,start)
                        local dg,tg=segmentDistance(f,t,goal)
                        if ds<=8 and self:ClearSegment(start,t,data.hazards) then edge(S,to,"walk",distance(start,t)/7,risk) end
                        if dg<=8 and self:ClearSegment(f,goal,data.hazards) then edge(from,G,"walk",distance(f,goal)/7,risk) end
                        if ds<=8 and dg<=8 and ts<=tg and self:ClearSegment(start,goal,data.hazards) then edge(S,G,"walk",distance(start,goal)/7,risk) end
                    end
                    directed(v.a,v.b)
                    if v.both then directed(v.b,v.a) end
                elseif (v.kind=="fly" or v.kind=="ship") and self:ClearSegment(a,a,data.hazards) and self:ClearSegment(b,b,data.hazards) then
                    -- Transport edges require manual confirmation of availability, never inferred from known taxi nodes.
                    edge(v.a,v.b,v.kind,tonumber(v.seconds) or 180,risk)
                end
            end
        end
    end
    local cost,prev,via,done={[S]=0},{},{},{}
    while true do
        local id,best=nil,math.huge
        for k,v in pairs(cost) do if not done[k] and (v<best or (v==best and (not id or k<id))) then id,best=k,v end end
        if not id then return nil,"unverified" end
        if id==G then break end
        done[id]=true
        for _,e in ipairs(adj[id]) do local c=best+e.cost; if not done[e.to] and c<(cost[e.to] or math.huge) then cost[e.to],prev[e.to],via[e.to]=c,id,e end end
    end
    local legs={}; local i=G
    while prev[i] do local a=prev[i]; local e=via[i]; table.insert(legs,1,{kind=e.kind,from=nodes[a],to=nodes[i],fromName=a,toName=i,risk=e.risk}); i=a end
    return {legs=legs,cost=cost[G],reviewed=true}
end
function H:Hint(step,guide,start,goal)
    if not E:IsHardcoreProfile(guide) then return nil end
    local function blocked(msg) return {kind="blocked",blocked=true,text=L[msg]} end
    if not valid(start) or not valid(goal) then return blocked("Hardcore: can't tell where you are. Check your map.") end
    local P=AetherGuide.Plain
    local hp,maximum=P(UnitHealth and UnitHealth("player")),P(UnitHealthMax and UnitHealthMax("player"))
    if hp and maximum and maximum>0 and hp/maximum<.5 then return blocked("Hardcore: low health. Recover before continuing.") end
    if P(UnitAffectingCombat and UnitAffectingCombat("player")) or P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return blocked("Hardcore: route paused while you're in combat or dead.") end
    local data,ctx=self:Data(),{allowCaution=E:GetSetting("hardcoreAllowCaution")==true}
    local plan=self:Plan(start,goal,data,ctx)
    -- 5.0 #84: spots where your characters died or nearly died (DangerEvidence.lua).
    -- A checked path around them wins, then the reference terrain path if it goes
    -- around, else the usual advice with a warning.
    local DE=E.DangerEvidence; local around,warn
    local spots=DE and DE.TravelHazards and DE:TravelHazards(start,goal) or {}
    if #spots>0 then
        local straight={{kind="walk",from=start,to=goal}}
        local hit=DE.PlanHits(plan and plan.legs or straight,spots)
        if hit then
            local merged={}; for k,v in pairs(data.hazards or {}) do merged[k]=v end
            for i,h in ipairs(spots) do merged["@evidence"..i]=h end
            local safer=self:Plan(start,goal,{nodes=data.nodes,edges=data.edges,hazards=merged},ctx)
            if safer then plan,around=safer,true
            else
                local detour=DE.ReferenceDetour and DE:ReferenceDetour(step,spots)
                if detour then return detour end
                warn=DE.TravelWarning(hit)
            end
        end
    end
    if not plan then
        local t=L["Hardcore: no checked path to this step. Watch the road, cliffs and enemies."]
        if warn then t=t.." "..warn end
        return {kind="blocked",blocked=true,text=t}
    end
    for _,leg in ipairs(plan.legs) do
        if leg.kind=="walk" and distance(start,leg.to)>4 then
            local t=around and L["Hardcore: checked path around a spot where your characters died or nearly died. Still watch for cliffs and enemies."] or L["Hardcore: checked path. Still watch for cliffs and enemies."]
            if warn then t=t.." "..warn end
            return {kind="reviewedWalk",target=leg.to,text=t,plan=plan}
        elseif leg.kind~="walk" then
            return {kind=leg.kind,target=leg.from,text=(L["Hardcore: confirm %s transport to %s before boarding."]):format(leg.kind,leg.toName),plan=plan}
        end
    end
    return {kind="arrived",text=L["Hardcore: the objective is close. Look around before going in."],plan=plan,blocked=true}
end
E:RegisterSetting({key="hardcoreAllowCaution",section="safety",default=false,label="Allow riskier checked paths (Hardcore)",tooltip="Let hardcore travel use paths someone has checked but marked as risky. Paths nobody has checked stay off."})
local function say(s) if print then AetherGuide.Out(E:ColorText("accent","AetherGuide: ")..s) end end
local function name(s) return s and s:match("^[%w_-]+$") and #s<=40 end
function H:Command(rest)
    local args={}; for word in (rest or ""):gmatch("%S+") do args[#args+1]=word end
    local cmd,a,b,kind=args[1],args[2],args[3],args[4]; local d=self:Data()
    local function changed() if E.ResetTravelHint then E:ResetTravelHint() end; if E.RouteLines then E.RouteLines:RefreshAll() end end
    if cmd=="mark" and name(a) then
        local pos=E.Travel:PlayerWorld(); if not valid(pos) then return say(L["Hardcore: can't tell where you are. Check your map."]) end
        if d.nodes[a] then return say("Node already exists; remove it before replacing.") end
        d.nodes[a]=pos; changed(); return say("Marked "..a.."; no edge is approved yet.")
    elseif cmd=="link" and name(a) and name(b) and a~=b and valid(d.nodes[a]) and valid(d.nodes[b]) and (kind=="walk" or kind=="fly" or kind=="ship") then
        local risk=tonumber(args[5] or "0"); if not risk or risk%1~=0 or risk<0 or risk>2 then return say("Risk must be 0, 1 or 2.") end
        if kind=="walk" and (distance(d.nodes[a],d.nodes[b])>250 or not self:ClearSegment(d.nodes[a],d.nodes[b],d.hazards)) then return say("Walk links must be <=250 yards on one continent and outside marked hazards.") end
        for _,v in ipairs(d.edges) do if v.a==a and v.b==b and v.kind==kind then return say("Link already exists; unlink first.") end end
        d.edges[#d.edges+1]={a=a,b=b,kind=kind,risk=risk,both=kind=="walk" and args[6]=="both"}; changed(); return say("Recorded your reviewed link. Recheck before use.")
    elseif cmd=="hazard" and name(a) then
        local radius=tonumber(b); local pos=E.Travel:PlayerWorld(); if not valid(pos) or not finite(radius) or radius<1 or radius>1000 then return say("Use hazard NAME RADIUS (1–1000 yards).") end
        pos.radius=radius; d.hazards[a]=pos; changed(); return say("Hazard recorded: "..a)
    elseif cmd=="unhazard" and name(a) then d.hazards[a]=nil; changed(); return say("Hazard removed.")
    elseif cmd=="unlink" and name(a) and name(b) then for i=#d.edges,1,-1 do local v=d.edges[i]; if v.a==a and v.b==b then table.remove(d.edges,i) end end; changed(); return say("Links removed.")
    elseif cmd=="remove" and name(a) then d.nodes[a]=nil; for i=#d.edges,1,-1 do local v=d.edges[i]; if v.a==a or v.b==a then table.remove(d.edges,i) end end; changed(); return say("Node removed.")
    elseif cmd=="list" then for id in pairs(d.nodes) do say("Node: "..id) end; for _,v in ipairs(d.edges) do say(v.a.." -> "..v.b.." "..v.kind.." risk "..v.risk) end; for id,v in pairs(d.hazards) do say("Hazard: "..id.." radius "..v.radius) end; return end
    say("/ag hctravel mark NAME | link A B walk|fly|ship [0-2] [both] | hazard NAME RADIUS | unhazard NAME | unlink A B | remove NAME | list")
end
E:RegisterSlash("hctravel",function(rest) H:Command(rest) end,"manage manually reviewed Hardcore travel links and hazards",true)
