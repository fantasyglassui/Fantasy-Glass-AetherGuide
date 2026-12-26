-- Bounded, cooperative A* on the reference region graph. No movement is automated.
local E=AetherGuide; local R=E.ReferenceWorld
local N={}; E.TerrainNavigation=N
local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local val={};for i=1,#alphabet do val[alphabet:byte(i)]=i-1 end
local dirs={{0,-1},{1,-1},{1,0},{1,1},{0,1},{-1,1},{-1,0},{-1,-1}}
local function field(s,i) return val[s:byte(i)]*4096+val[s:byte(i+1)]*64+val[s:byte(i+2)] end
local function bit(v,i) return math.floor(v/2^i)%2 end
local function finite(v) return type(v)=="number" and v==v and v>=0 and v<=1 end
function N:Node(z,id)
    local c=math.floor((id-1)/4);local r=(id-1)%4+1;local n=z.grid
    if c<0 or c>=n*n or r==4 then return end
    local i=(c*3+r-1)*8+1;local mask=field(z.packed,i)
    if mask==0 then return end
    local p=val[z.packed:byte(i+7)]
    return mask,field(z.packed,i+3),z.packed:sub(i+6,i+6)=="1",(c%n+(p%4+.5)/4)/n,(math.floor(c/n)+(math.floor(p/4)+.5)/4)/n
end
function N:Locate(z,x,y)
    if not finite(x) or not finite(y) then return end
    local n=z.grid;local xx=math.min(n-1e-8,x*n);local yy=math.min(n-1e-8,y*n);local i,j=math.floor(xx),math.floor(yy)
    local b=math.floor((yy-j)*4)*4+math.floor((xx-i)*4);local found
    for r=1,3 do local id=4*(j*n+i)+r;local mask,_,wet=self:Node(z,id);if mask and not wet and bit(mask,b)==1 then if found then return nil end;found=id end end
    return found
end
function N:XY(z,id) local _,_,_,x,y=self:Node(z,id);return x,y end
function N:Distance(z,x,y,a,b) local r=z.rect;return math.sqrt(((x-a)*(r[4]-r[2]))^2+((y-b)*(r[3]-r[1]))^2) end
local function push(h,node)
    local i=#h+1;while i>1 do local p=math.floor(i/2);if h[p][1]<=node[1] then break end;h[i]=h[p];i=p end;h[i]=node
end
local function pop(h)
    local first=h[1];local last=table.remove(h);if #h==0 then return first end
    local i=1;while i*2<=#h do local j=i*2;if j<#h and h[j+1][1]<h[j][1] then j=j+1 end;if h[j][1]>=last[1] then break end;h[i]=h[j];i=j end;h[i]=last;return first
end
function N:Search(z,start,goal,cooperative)
    local gx,gy=self:XY(z,goal);local sx,sy=self:XY(z,start);if not gx or not sx then return nil,"endpoint unavailable" end
    local costs,prev,heap={[start]=0},{},{};push(heap,{self:Distance(z,sx,sy,gx,gy),0,start})
    local expanded=0;local n=z.grid
    while #heap>0 do
        local p=pop(heap);local g,id=p[2],p[3]
        if g==costs[id] then
            if id==goal then local rev={id};while prev[id] do id=prev[id];rev[#rev+1]=id end;local path={};for i=#rev,1,-1 do path[#path+1]=rev[i] end;return {ids=path,yards=g,reviewed=false} end
            expanded=expanded+1;if expanded>14000 then return nil,"search limit" end
            if cooperative and expanded%96==0 then coroutine.yield() end
            local _,conn,wet,x,y=self:Node(z,id);local c=math.floor((id-1)/4);local cx,cy=c%n,math.floor(c/n)
            if not wet then for d,v in ipairs(dirs) do local r=math.floor(conn/4^(d-1))%4;local a,b=cx+v[1],cy+v[2]
                if r>0 and a>=0 and a<n and b>=0 and b<n then local j=4*(b*n+a)+r;local mask,back,w,xx,yy=self:Node(z,j)
                    if mask and not w and math.floor(back/4^((d+3)%8))%4==(id-1)%4+1 then
                        local nextCost=g+math.max(.01,self:Distance(z,x,y,xx,yy));if nextCost<(costs[j] or math.huge) then costs[j]=nextCost;prev[j]=id;push(heap,{nextCost+self:Distance(z,xx,yy,gx,gy),nextCost,j}) end
                    end
                end
            end end
        end
    end
    return nil,"no connected dry region"
end
-- Every node reachable on foot from start (6.0 final #6, recovery routes):
-- costs = { [node] = yards }, prev = { [node] = node before it }, and
-- whether it stopped at the limit before reaching everything. Water and
-- unconnected regions (cliffs) are never entered.
function N:Flood(z,start,limit,cooperative)
    local sx,sy=self:XY(z,start);if not sx then return nil end
    local costs,prev,heap={[start]=0},{},{};push(heap,{0,0,start})
    local expanded,n=0,z.grid;limit=limit or 30000
    while #heap>0 do
        local p=pop(heap);local g,id=p[2],p[3]
        if g==costs[id] then
            expanded=expanded+1;if expanded>limit then return costs,prev,true end
            if cooperative and expanded%256==0 then coroutine.yield() end
            local _,conn,wet,x,y=self:Node(z,id);local c=math.floor((id-1)/4);local cx,cy=c%n,math.floor(c/n)
            if not wet then for d,v in ipairs(dirs) do local r=math.floor(conn/4^(d-1))%4;local a,b=cx+v[1],cy+v[2]
                if r>0 and a>=0 and a<n and b>=0 and b<n then local j=4*(b*n+a)+r;local mask,back,w,xx,yy=self:Node(z,j)
                    if mask and not w and math.floor(back/4^((d+3)%8))%4==(id-1)%4+1 then
                        local nextCost=g+math.max(.01,self:Distance(z,x,y,xx,yy));if nextCost<(costs[j] or math.huge) then costs[j]=nextCost;prev[j]=id;push(heap,{nextCost,nextCost,j}) end
                    end
                end
            end end
        end
    end
    return costs,prev,false
end
-- The map points (0-1) from the flood's start to goal, or nil.
function N:PathTo(z,prev,start,goal)
    local rev,id,guard={goal},goal,0
    while id~=start do id=prev[id];guard=guard+1;if not id or guard>100000 then return nil end;rev[#rev+1]=id end
    local out={};for i=#rev,1,-1 do local x,y=self:XY(z,rev[i]);out[#out+1]={x=x,y=y} end
    return out
end
function N:Reset()
    self.job, self.result = nil, nil
    if self.campaignRuntime then self.campaignRuntime.job = nil end
end
function N:Tick()
    local j=self.job;if not j then return end
    local ok,result,why=coroutine.resume(j.co)
    if not ok or coroutine.status(j.co)=="dead" then
        self.job=nil;self.result={map=j.map,start=j.start,goal=j.goal,path=ok and result or nil,why=ok and why or "search error"}
        if not ok then E:ReportError("reference terrain",result) end
        if E.ResetTravelHint then E:ResetTravelHint() end
        if E.RouteLines then E.RouteLines:RefreshWorldMap() end
    end
end
E:RegisterNavigationTask("referenceTerrain",.025,function()return N.job~=nil end,function()N:Tick()end)
-- When the terrain data can't help (no path, an endpoint off the graph, or the
-- search still running), give no hint: the plain arrow and the step's own note
-- carry on. A "blocked" hint would hide the arrow, which is only right in
-- hardcore travel (HardcoreTravel.lua).
local function blocked() return nil end
function N:Hint(map,x,y,gx,gy)
    -- Not unpacked yet: no hint until the background unpacking is done (10.1.2).
    local z=(R.ZoneReady or R.Zone)(R,map);if not z then self:Reset();return nil end
    local a,b=self:Locate(z,x,y),self:Locate(z,gx,gy)
    if not a or not b then self:Reset();return blocked("endpoint unavailable or ambiguous") end
    local old=self.result;local index
    if old and old.map==map and old.goal==b and old.path then for i,id in ipairs(old.path.ids) do if id==a then index=i;break end end end
    if index then
        local path=old.path.ids;local tx,ty=gx,gy
        if index<#path then tx,ty=self:XY(z,path[index+1]) end
        local target=E.Travel.ToWorld(map,tx,ty);if not target then return blocked("world position unavailable") end
        local points={{x=x,y=y}};local last=math.min(#path,index+63);for i=index+1,last do local px,py=self:XY(z,path[i]);points[#points+1]={x=px,y=py} end;if last==#path then points[#points+1]={x=gx,y=gy} end
        return {kind="referenceWalk",target=target,text=(E.L and E.L["Follow the arrow around cliffs and water."]) or "Follow the arrow around cliffs and water.",referenceMap=map,referencePoints=points}
    end
    if old and old.map==map and old.start==a and old.goal==b and not old.path then return blocked(old.why or "no path") end
    if a==b then self.result={map=map,start=a,goal=b,path={ids={a},yards=0}};return self:Hint(map,x,y,gx,gy) end
    if not self.job or self.job.map~=map or self.job.start~=a or self.job.goal~=b then
        self.result=nil;self.job={map=map,start=a,goal=b,co=coroutine.create(function()return self:Search(z,a,b,true)end)}
    end
    return blocked("calculating route")
end
E:RegisterCallback("STEP_CHANGED",function()N:Reset()end)
E:RegisterCallback("SETTING_CHANGED",function(key) if key=="referenceNavigation" then N:Reset() end end)

-- Offline campaign reference audit, derived from the supplied Kalimdor pack
-- (Polestar / Leffe navigation maps, format 5, 2026-11-16).
-- Only map coverage and AetherGuide's own candidate coordinates are retained.
-- No external router or packed terrain is embedded. This is advisory, not
-- an accessibility decision: a blocked base cell can have another floor.
N.KalimdorAudit={tiles={[1411]=39, [1412]=32, [1413]=74, [1438]=62, [1439]=47, [1440]=59, [1441]=30, [1442]=35, [1443]=38, [1444]=74, [1445]=44, [1446]=72, [1447]=70, [1448]=29, [1449]=28, [1450]=12, [1451]=56, [1452]=42, [1454]=7, [1456]=4, [1457]=8, [2482]=25, [2652]=9}, aligned={[1411]=true, [1413]=true, [1438]=true, [1439]=true, [1440]=true, [1441]=true, [1442]=true, [1443]=true, [1444]=true, [1445]=true, [1446]=true, [1447]=true, [1448]=true, [1449]=true, [1450]=true, [1451]=true, [1452]=true, [1454]=true, [1456]=true, [1457]=true}, frameMismatch={[1412]=true}}
N.EasternKingdomsAudit={tiles={[1416]=19, [1417]=28, [1418]=17, [1419]=13, [1420]=45, [1421]=34, [1422]=24, [1423]=54, [1424]=27, [1425]=32, [1426]=33, [1427]=18, [1428]=22, [1429]=23, [1430]=9, [1431]=22, [1432]=20, [1433]=13, [1434]=57, [1435]=30, [1436]=34, [1437]=65, [1453]=9, [2548]=43}, aligned={[1416]=true, [1417]=true, [1418]=true, [1419]=true, [1420]=true, [1421]=true, [1422]=true, [1424]=true, [1425]=true, [1426]=true, [1427]=true, [1428]=true, [1429]=true, [1430]=true, [1431]=true, [1432]=true, [1434]=true, [1435]=true, [1436]=true, [1437]=true}, frameMismatch={[1433]=true, [1453]=true, [1423]=true}}
local reviewPoints={
    ["1425:0.803000,0.815000"]="base_water",

    ["1444:0.454000,0.650000"]="base_water",
    ["1449:0.631000,0.691000"]="base_water",
    ["1454:0.317000,0.378000"]="base_blocked",
    ["1454:0.343000,0.394000"]="base_blocked",
    ["1454:0.350000,0.383000"]="base_blocked",
    ["1454:0.370000,0.595000"]="base_blocked",
    ["1454:0.380000,0.377000"]="base_blocked",
    ["1454:0.385000,0.861000"]="base_blocked",
    ["1454:0.387000,0.359000"]="base_blocked",
    ["1454:0.389000,0.384000"]="base_blocked",
    ["1454:0.392000,0.863000"]="base_blocked",
    ["1454:0.427000,0.530000"]="base_blocked",
    ["1454:0.430000,0.537000"]="base_blocked",
    ["1454:0.439000,0.546000"]="base_blocked",
    ["1454:0.451000,0.639000"]="base_blocked",
    ["1454:0.482000,0.453000"]="base_blocked",
    ["1454:0.485000,0.454000"]="base_blocked",
    ["1454:0.526000,0.490000"]="base_blocked",
    ["1454:0.541000,0.684000"]="base_blocked",
    ["1454:0.555000,0.341000"]="base_blocked",
    ["1454:0.563000,0.467000"]="base_blocked",
    ["1454:0.572000,0.533000"]="base_blocked",
    ["1454:0.595000,0.366000"]="base_blocked",
    ["1454:0.755000,0.254000"]="base_blocked",
    ["1454:0.760000,0.254000"]="base_blocked",
    ["1454:0.765000,0.244000"]="base_blocked",
    ["1454:0.804000,0.324000"]="base_blocked",
    ["1456:0.246000,0.226000"]="base_blocked",
    ["1456:0.253000,0.153000"]="base_blocked",
    ["1456:0.256000,0.207000"]="base_blocked",
    ["1456:0.344000,0.469000"]="base_blocked",
    ["1456:0.540000,0.808000"]="base_blocked",
    ["1456:0.572000,0.874000"]="base_blocked",
    ["1456:0.585000,0.883000"]="base_blocked",
    ["1456:0.757000,0.316000"]="base_blocked",
    ["1456:0.765000,0.272000"]="base_blocked",
    ["1457:0.312000,0.845000"]="base_blocked",
    ["1457:0.348000,0.093000"]="base_blocked",
    ["1457:0.354000,0.084000"]="base_blocked",
    ["1457:0.383000,0.810000"]="base_blocked",
    ["1457:0.391000,0.816000"]="base_blocked",
    ["1457:0.395000,0.812000"]="base_blocked",
    ["1457:0.404000,0.887000"]="base_blocked",
    ["1457:0.418000,0.856000"]="base_blocked",
    ["1457:0.552000,0.240000"]="base_blocked",
    ["1457:0.554000,0.250000"]="base_blocked",
    ["1457:0.562000,0.244000"]="base_blocked",
    ["1457:0.618000,0.392000"]="base_blocked",
    ["1457:0.695000,0.678000"]="base_blocked",
}
function N:KalimdorPointReview(step,map,x,y)
    if type(step)~="table" or (step.action~="ACCEPT" and step.action~="TURNIN") then return nil end
    local mid=tonumber(step.zoneMapId); local a,b=tonumber(step.x),tonumber(step.y)
    local unit=step.coordUnit or "percent"
    if not mid or not (self.KalimdorAudit.aligned[mid] or self.EasternKingdomsAudit.aligned[mid]) or not a or not b then return nil end
    if unit=="percent" then a,b=a/100,b/100 elseif unit~="normalized" then return nil end
    if not finite(a) or not finite(b) then return nil end
    -- If a caller passes the live preview location, only annotate the actual
    -- authored point; a client-provided dynamic waypoint may have moved.
    if map~=nil and (map~=mid or not finite(x) or not finite(y) or math.abs(x-a)>1e-9 or math.abs(y-b)>1e-9) then return nil end
    return reviewPoints[("%d:%.6f,%.6f"):format(mid,a,b)]
end
function N:KalimdorCoverage(map)
    local a,continent=self.KalimdorAudit,1
    if not a.tiles[map] then a,continent=self.EasternKingdomsAudit,0 end
    if not a.tiles[map] then return nil end
    return {continent=continent, tiles=a.tiles[map], frame=a.frameMismatch[map] and "mismatch" or a.aligned[map] and "aligned" or "unknown"}
end
-- A review request is explicit and read-only. It never sets a waypoint,
-- changes quest state, or replaces the current native navigation search.
-- Use the optional already-loaded external engine only through its API.
-- No Polestar installation is required for the offline audit or native arrow.
local function number(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end

-- The measured evidence tables (about 800 KB of text) live in a load-on-
-- demand module, AetherGuide_TerrainEvidence (Modules.lua): logging in
-- doesn't parse or hold them. The first lookup loads the module, out of
-- combat only; until it is in, every lookup is unknown (nil), which the
-- callers already treat as "no evidence".
local evidence
local NO_EVIDENCE = setmetatable({}, { __newindex = function() end })
N.EVIDENCE_MODULE = "AetherGuide_TerrainEvidence"
function N:RegisterEvidence(t)
    if type(t) == "table" then evidence = t end
end
function N:LoadEvidence()
    if evidence then return true end
    if self.evidenceFailed then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    local R = E.ReferenceWorld
    if not (R and R.Load) then self.evidenceFailed = true; return false end
    local ok = R:Load(self.EVIDENCE_MODULE)
    if not ok or not evidence then self.evidenceFailed = true end
    return evidence ~= nil
end
function N:EvidenceLoaded() return evidence ~= nil end
-- peek: a lookup on a hot path (the travel planner each step) never loads
-- the module; it only reads it once something else has.
local function Evidence(name, peek)
    if not evidence and not peek then N:LoadEvidence() end
    local t = evidence and evidence[name]
    return type(t) == "table" and t or NO_EVIDENCE
end
-- CONTINUATION31 EVIDENCE DATA
-- BEGIN GENERATED CONTINUATION31 EVIDENCE
-- Authored-coordinate evidence from the local base-cardinal audit.
-- Same component is a modeled connection, never live walkability.
-- baseEvidence: in the AetherGuide_TerrainEvidence module (Evidence("base")).
local frameCandidates={
    [1412]={continent=1,reference={-3697.917,-3089.583,-272.917,2047.917},native={-3835.4,-3675.0,266.7,2479.2}},
    [1423]={continent=0,reference={1218.75,-6056.25,3800.0,-2185.417},native={825.0,-6558.3,3691.7,-2256.2}},
    [1433]={continent=0,reference={-10022.916,-3741.667,-8575.0,-1570.833},native={-10022.9,-3852.1,-8575.0,-1681.2}},
    [1453]={continent=0,reference={-9175.205,36.701,-8278.851,1380.971},native={-9154.2,-14.6,-7995.8,1722.9}},
}
-- END GENERATED CONTINUATION31 EVIDENCE

-- Lookup only exact, authored coordinates on aligned maps. Dynamic quest
-- waypoints, absent records, and conflicting frames must stay unknown.
local pointActions={ACCEPT=true,TURNIN=true,COMPLETE=true,FLY=true,HEARTH=true,TRAVEL=true,
    TRAIN=true,GRIND=true,GATHER_LOOP=true,TRAIN_RANK=true,LEARN_PROFESSION=true,BUY=true}
function N:BasePointEvidence(step,map,x,y)
    if type(step)~="table" or not pointActions[step.action] then return nil end
    local mid=tonumber(step.zoneMapId);local a,b=tonumber(step.x),tonumber(step.y)
    if not mid or not (self.KalimdorAudit.aligned[mid] or self.EasternKingdomsAudit.aligned[mid]) or not number(a) or not number(b) then return nil end
    local unit=step.coordUnit or "percent"
    if unit=="percent" then a,b=a/100,b/100 elseif unit~="normalized" then return nil end
    if not finite(a) or not finite(b) then return nil end
    if map~=nil and (map~=mid or not finite(x) or not finite(y) or math.abs(x-a)>1e-9 or math.abs(y-b)>1e-9) then return nil end
    -- A nearby live objective must not inherit the authored floor or component.
    if math.abs(a*1e6-math.floor(a*1e6+.5))>.001 or math.abs(b*1e6-math.floor(b*1e6+.5))>.001 then return nil end
    if map and (math.abs(x-a)>1e-9 or math.abs(y-b)>1e-9) then return nil end
    local v=Evidence("base")[("%d:%.6f,%.6f"):format(mid,a,b)]
    if not v then return nil end
    return {base=({[0]="blocked",[1]="ground",[2]="water",[3]="no_grid"})[v[1]],component=v[2],alternateDryFloor=v[3]}
end

-- BEGIN GENERATED CONTINUATION32 COSTS
-- baseRouteCosts: in the AetherGuide_TerrainEvidence module (Evidence("baseCosts")).
-- END GENERATED CONTINUATION32 COSTS
local function baseRouteCost(map,a,b)
    local x=("%.6f,%.6f"):format(a.x,a.y)
    local y=("%.6f,%.6f"):format(b.x,b.y)
    if y<x then x,y=y,x end
    return Evidence("baseCosts")[("%d:%s:%s"):format(map,x,y)]
end

-- BEGIN GENERATED CONTINUATION36 DIRECTED COSTS
-- layeredRouteCosts: in the AetherGuide_TerrainEvidence module (Evidence("layered")).
-- END GENERATED CONTINUATION36 DIRECTED COSTS
-- drySearchFailures: in the AetherGuide_TerrainEvidence module (Evidence("dryFailures")).
local function layeredRouteCost(map,a,b,peek)
    return Evidence("layered",peek)[("%d:%.6f,%.6f:%.6f,%.6f"):format(map,a.x,a.y,b.x,b.y)]
end

-- Exact-coordinate directed evidence only. Missing entries are unknown, not
-- zero distance or a reason to substitute a reverse/base-layer cost.
function N:DirectedCampaignCost(map, ax, ay, bx, by, peek)
    if not number(map) or map <= 0 or map % 1 ~= 0 or not finite(ax) or not finite(ay) or not finite(bx) or not finite(by) then return nil end
    local coverage = self:KalimdorCoverage(map)
    if not coverage or coverage.frame ~= "aligned" then return nil end
    -- The evidence keys represent six-decimal normalized coordinates.
    -- Do not round an arbitrary live location into an authored waypoint.
    for _, v in ipairs({ax, ay, bx, by}) do
        if math.abs(v - math.floor(v*1000000+0.5)/1000000) > 1e-9 then return nil end
    end
    if ax == bx and ay == by then return 0 end
    local r = layeredRouteCost(map, {x=ax,y=ay}, {x=bx,y=by}, peek)
    return r and r[1]/4 or nil
end

-- Positive equivalence in the imported dry cardinal graph. An unresolved
-- pair is not a blocked route: floors, arcs, swimming, and diagonal-only
-- connections were deliberately excluded. Never bridge skipped steps.
local function transport(p)
    local action=type(p)=="table" and type(p.step)=="table" and p.step.action
    return action=="FLY" or action=="HEARTH"
end
function N:ReviewablePair(a,b)
    return type(a)=="table" and type(b)=="table" and number(a.index) and a.index>=1
        and a.index%1==0 and b.index==a.index+1 and not transport(a)
end
function N:BasePreviewEvidence(route)
    local out={connected=0,different=0,unresolved=0,total=0,floors=0,points={},details={},costed=0,modeledYards=0,layeredCosted=0,layeredYards=0,layeredBridges=0}
    if type(route)~="table" or type(route.points)~="table" or not self:KalimdorCoverage(route.mapID) then return out end
    local previous,previousEvidence
    for i=1,math.min(8,#route.points) do
        local p=route.points[i]
        local e=type(p)=="table" and self:BasePointEvidence(p.step,route.mapID,p.x,p.y) or nil
        out.points[i]=e or false
        if e and e.alternateDryFloor and e.base~="ground" then out.floors=out.floors+1 end
        if i>1 then
            local d={from=type(previous)=="table" and previous.index or "?",to=type(p)=="table" and p.index or "?",status="unresolved"}
            d.transport=transport(previous)
            if self:ReviewablePair(previous,p) then
                if not previousEvidence or not e then
                    d.endpointStatus = "missing"
                elseif previousEvidence.component == 0 or e.component == 0 then
                    d.endpointStatus = (previousEvidence.alternateDryFloor or e.alternateDryFloor)
                        and "floor" or "no_dry_base"
                end
            end
            if self:ReviewablePair(previous,p) and previousEvidence and e then
                if previousEvidence.component>0 and e.component>0 then
                    d.status=previousEvidence.component==e.component and "connected" or "different"
                    if d.status=="connected" then d.modeledYards=baseRouteCost(route.mapID,previous,p) end
                end
                -- Direction is intentional; one-way arcs may make the reverse cost different.
                local layer=layeredRouteCost(route.mapID,previous,p)
                if not layer then
                    local key=("%d:%.6f,%.6f:%.6f,%.6f"):format(route.mapID,previous.x,previous.y,p.x,p.y)
                    d.searchFailure=Evidence("dryFailures")[key]
                end
                if layer then
                    d.layeredYards=layer[1]/4;d.layeredFloorNodes=layer[2];d.layeredArcs=layer[3]
                    local reverse=layeredRouteCost(route.mapID,p,previous)
                    if reverse then d.layeredReverseYards=reverse[1]/4 end
                    if d.status=="different" then d.layeredBridge=true;out.layeredBridges=out.layeredBridges+1 end
                    out.layeredCosted=out.layeredCosted+1;out.layeredYards=out.layeredYards+d.layeredYards
                end
            end
            if d.modeledYards~=nil then out.costed=out.costed+1;out.modeledYards=out.modeledYards+d.modeledYards end
            out.total=out.total+1;out[d.status]=out[d.status]+1;out.details[#out.details+1]=d
        end
        previous,previousEvidence=p,e
    end
    return out
end

-- Four known disagreements: compare both offline rectangles against five
-- interior live-map samples. The chosen tolerance (2 yd) is deliberately
-- much smaller than any of the four measured frame discrepancies.
-- Read-only: never rewrite the author's coordinates or the client's map.
function N:CheckLiveFrame(map)
    local f=frameCandidates[map]
    if not f then return {status="not_applicable"} end
    local state={status="unavailable"}
    self.frameReview=self.frameReview or {};self.frameReview[map]=state
    if InCombatLockdown and InCombatLockdown() then state.status="combat";return state end
    local world=E.RouteAhead and E.RouteAhead.ToWorld
    if type(world)~="function" then return state end
    local rn,rr=0,0
    for _,p in ipairs({{.1,.1},{.9,.1},{.1,.9},{.9,.9},{.5,.5}}) do
        local ok,w=pcall(world,map,p[1],p[2])
        if not ok or type(w)~="table" or w.cont~=f.continent or not number(w.x) or not number(w.y) then return state end
        local function errorFor(r)
            local x=r[3]+(r[1]-r[3])*p[2];local y=r[4]+(r[2]-r[4])*p[1]
            return math.max(math.abs(w.x-x),math.abs(w.y-y))
        end
        rn=math.max(rn,errorFor(f.native));rr=math.max(rr,errorFor(f.reference))
    end
    state.nativeError,state.referenceError=rn,rr
    state.status=rn<=2 and (rr<=2 and "ambiguous" or "native") or rr<=2 and "reference" or "neither"
    return state
end
-- frameDistances: in the AetherGuide_TerrainEvidence module (Evidence("frameDistances")).

-- Advisory only. Never reuse an aligned-map distance, infer the reverse
-- direction, or feed tentative map frames to the active waypoint engine.
function N:FramePreview(route)
    if type(route)~="table" or type(route.points)~="table" then return end
    local map=route.mapID
    if not frameCandidates[map] then return end
    local state=self:CheckLiveFrame(map)
    local distances=Evidence("frameDistances")[state.status]
    if not distances then return state end
    local function authored(p)
        local s=type(p)=="table" and p.step
        if type(s)~="table" or s.gameWaypoint or s.zoneMapId~=map or not finite(p.x) or not finite(p.y) then return false end
        local scale=(s.coordUnit==nil or s.coordUnit=="percent") and 100 or s.coordUnit=="normalized" and 1
        if not scale or not number(s.x) or not number(s.y) then return false end
        for _,v in ipairs({p.x,p.y}) do
            if math.abs(v*1e6-math.floor(v*1e6+.5))>.001 then return false end
        end
        return math.abs(s.x/scale-p.x)<=1e-9 and math.abs(s.y/scale-p.y)<=1e-9
    end
    local report={legs=0,total=0,yards=0,excluded=0}
    for i=2,math.min(8,#route.points) do
        local a,b=route.points[i-1],route.points[i]
        if self:ReviewablePair(a,b) and authored(a) and authored(b) then
            report.total=report.total+1
            local key=("%d:%.6f,%.6f:%.6f,%.6f"):format(map,a.x,a.y,b.x,b.y)
            local cost=distances[key]
            if cost then
                report.legs=report.legs+1
                report.yards=report.yards+cost/4
            end
        else report.excluded=report.excluded+1 end
    end
    return state,report
end
function N:LiveFrameStatus(map) return self.frameReview and self.frameReview[map] end
function N:NativeFrameAllowed(map)
    local c=self:KalimdorCoverage(map)
    return c and (c.frame=="aligned" or (c.frame=="mismatch" and self:CheckLiveFrame(map).status=="native")) or false
end
local function matchingNativeRect(map,z)
    local f=frameCandidates[map]
    if not f then return true end
    if type(z)~="table" or type(z.rect)~="table" then return false end
    for i=1,4 do if not number(z.rect[i]) or math.abs(z.rect[i]-f.native[i])>.01 then return false end end
    return true
end
function N:KalimdorLegKey(route)
    if type(route)~="table" or type(route.points)~="table" then return nil end
    local a,b=route.points[1],route.points[2]
    if type(a)~="table" or type(b)~="table" or not self:KalimdorCoverage(route.mapID) or not finite(a.x) or not finite(a.y) or not finite(b.x) or not finite(b.y) then return nil end
    return tostring(transport(a)).."|"..tostring(transport(b)).."|"..("%s:%s:%s:%.8f:%.8f:%s:%.8f:%.8f"):format(tostring(route.guideID),tostring(route.mapID),tostring(a.index),a.x,a.y,tostring(b.index),b.x,b.y)
end
function N:CancelKalimdorReview()
    local old=self.kalimdorReview; self.kalimdorReview=nil
    if old and old.job and old.engine and type(old.engine.Cancel)=="function" then pcall(old.engine.Cancel,old.job) end
end
function N:KalimdorReviewStatus(route)
    local key=self:KalimdorLegKey(route); local old=self.kalimdorReview
    if key and old and old.key==key and (not old.preview or old.previewKey==self:PreviewKey(route)) then return old end
end
function N:ReviewKalimdorLeg(route,done)
    local key=self:KalimdorLegKey(route)
    self:CancelKalimdorReview()
    if not key or not self:ReviewablePair(route.points[1],route.points[2]) then return nil end
    local state={key=key,status="pending"}; self.kalimdorReview=state
    local function finish(status,cost,yards)
        if self.kalimdorReview~=state or state.status~="pending" then return end
        state.status,state.cost,state.yards,state.job=status,cost,yards,nil
        if type(done)=="function" then pcall(done,state) end
    end
    if InCombatLockdown and InCombatLockdown() then finish("combat");return state end
    local engine=Polestar_NavEngine
    if type(engine)~="table" or type(engine.Available)~="function" or type(engine.FindCost)~="function" or type(engine.Cancel)~="function" then finish("unavailable");return state end
    local continent=self:KalimdorCoverage(route.mapID).continent
    local ok,available=pcall(engine.Available,continent)
    if not ok or available~=true then finish("unavailable");return state end
    -- Both engines use the live C_Map conversion, in UnitPosition's frame.
    local world=E.RouteAhead and E.RouteAhead.ToWorld
    if type(world)~="function" then finish("coordinates");return state end
    local a,b=route.points[1],route.points[2]
    local oka,from=pcall(world,route.mapID,a.x,a.y); local okb,to=pcall(world,route.mapID,b.x,b.y)
    if not oka or not okb or type(from)~="table" or type(to)~="table" or from.cont~=continent or to.cont~=continent
        or not number(from.x) or not number(from.y) or not number(to.x) or not number(to.y) then finish("coordinates");return state end
    local profile
    if UnitFactionGroup then local yes, side=pcall(UnitFactionGroup,"player");if yes then profile=side end end
    if profile~="Alliance" and profile~="Horde" then profile=nil end
    state.source="polestar"
    state.engine=engine
    local started,job=pcall(engine.FindCost,continent,{x=from.x,y=from.y},{x=to.x,y=to.y},function(cost,reason,result)
        if number(cost) and cost>=0 then
            local yards=type(result)=="table" and result.yards
            finish("modeled",cost,number(yards) and yards>=0 and yards<1e7 and yards or nil)
        else finish("not_found") end
    end,{waterWalking=false,profile=profile,style="balanced"})
    if not started or (state.status=="pending" and not job) then finish("unavailable")
    elseif state.status=="pending" then state.job=job end
    return state
end
-- Independent native advisory search: never replaces the active navigation job.
function N:ReviewNativeLeg(route,done)
    local key=self:KalimdorLegKey(route)
    self:CancelKalimdorReview()
    if not key or not self:ReviewablePair(route.points[1],route.points[2]) then return nil end
    local state={key=key,status="pending",source="native",done=done}
    self.kalimdorReview=state
    if InCombatLockdown and InCombatLockdown() then state.status="combat";return state end
    -- Native rectangles are not trusted for maps with conflicting frames.
    if not self:NativeFrameAllowed(route.mapID) then state.status="coordinates";return state end
    local map=route.mapID
    local a,b=route.points[1],route.points[2]
    local ax,ay,bx,by=a.x,a.y,b.x,b.y
    state.co=coroutine.create(function()
        local z=R and R.Zone and R:Zone(map)
        if not z then return nil,"unavailable" end
        if not matchingNativeRect(map,z) then return nil,"coordinates" end
        local start,goal=self:Locate(z,ax,ay),self:Locate(z,bx,by)
        if not start or not goal then return nil,"endpoints" end
        local result,why=self:Search(z,start,goal,true)
        if not result then return nil,why=="search limit" and "limit" or "not_found" end
        return result.yards,"modeled"
    end)
    return state
end
-- Assess the visible same-map preview, not just the first leg. Bounded to
-- seven legs; do not bridge missing/ambiguous endpoints or map transitions.
function N:PreviewKey(route)
    local key=self:KalimdorLegKey(route);if not key then return nil end
    local parts={key,tostring(math.min(8,#route.points))}
    for i=3,math.min(8,#route.points) do
        local p=route.points[i]
        if type(p)~="table" or not finite(p.x) or not finite(p.y) then parts[#parts+1]="invalid"
        else parts[#parts+1]=tostring(transport(p)).."|"..("%s:%.8f:%.8f"):format(tostring(p.index),p.x,p.y) end
    end
    return table.concat(parts,"|")
end
function N:ReviewNativePreview(route,done)
    local key=self:KalimdorLegKey(route)
    self:CancelKalimdorReview()
    if not key then return nil end
    local state={key=key,status="pending",source="native",done=done,preview=true,previewKey=self:PreviewKey(route),details={},legs=0,failed=0,total=0,yards=0}
    self.kalimdorReview=state
    if InCombatLockdown and InCombatLockdown() then state.status="combat";return state end
    if not self:NativeFrameAllowed(route.mapID) then state.status="coordinates";return state end
    local points={}
    for i=1,math.min(8,#route.points) do
        local p=route.points[i];points[i]=type(p)=="table" and {x=p.x,y=p.y,index=p.index,linked=self:ReviewablePair(route.points[i-1],p)} or {}
    end
    state.total=#points-1
    local map=route.mapID
    state.co=coroutine.create(function()
        local z=R and R.Zone and R:Zone(map)
        if not z then return nil,"unavailable" end
        if not matchingNativeRect(map,z) then return nil,"coordinates" end
        local previous
        for i,p in ipairs(points) do
            local node=finite(p.x) and finite(p.y) and self:Locate(z,p.x,p.y)
            if i>1 then
                local result,why
                if p.linked and previous and node then result,why=self:Search(z,previous,node,true) end
                local detail={from=points[i-1].index,to=p.index,status="endpoints"}
                state.details[#state.details+1]=detail
                if result and number(result.yards) and result.yards>=0 then
                    state.legs=state.legs+1;state.yards=state.yards+result.yards
                    detail.status="modeled";detail.yards=result.yards
                else
                    state.failed=state.failed+1
                    if why=="search limit" then state.limited=(state.limited or 0)+1;detail.status="limit"
                    elseif p.linked and previous and node then detail.status="not_found" end
                end
                coroutine.yield()
            end
            previous=node
        end
        return state.yards,state.failed==0 and "modeled" or "partial"
    end)
    return state
end
function N:TickNativeReview()
    local state=self.kalimdorReview
    if not state or state.source~="native" or not state.co then return end
    local ok,yards,status
    if InCombatLockdown and InCombatLockdown() then ok,status=true,"combat"
    else
        ok,yards,status=coroutine.resume(state.co)
        if ok and coroutine.status(state.co)~="dead" then return end
    end
    state.co=nil
    state.status=ok and status or "unavailable"
    if state.status=="modeled" then
        if number(yards) and yards>=0 then state.yards=yards else state.status="unavailable" end
    end
    local done=state.done;state.done=nil
    if type(done)=="function" then pcall(done,state) end
end
E:RegisterNavigationTask("nativeCampaignReview",.025,function() local s=N.kalimdorReview;return s and s.source=="native" and s.co~=nil end,function() N:TickNativeReview() end)
E:RegisterCallback("STEP_CHANGED",function() N:CancelKalimdorReview() end)
E:RegisterCallback("GUIDE_COMPLETED",function() N:CancelKalimdorReview() end)

-- DEV14.39: locally generated dry multilayer graph. Compact binary tiles are
-- supplied by an optional local data pack, not fetched by the game client.
local function integer(v,lo,hi) return number(v) and v%1==0 and v>=lo and v<=hi end
local function u32(s,p)
    local a,b,c,d=s:byte(p,p+3);return a+b*256+c*65536+d*16777216
end
function N:RegisterDirectedTiles(pack)
    if type(pack)~="table" or pack.format~="AG-runtime-dry-v1" or not integer(pack.n,1,256) or not integer(pack.nx,1,256) or not integer(pack.ny,1,256) or not integer(pack.cost,1,10000) or not integer(pack.continent,0,1) or type(pack.tiles)~="table" or type(pack.points)~="table" then return false end
    local size=pack.n^2
    local bytes,count=0,0
    for k,t in pairs(pack.tiles) do
        if not integer(k,1,pack.nx*pack.ny) or type(t)~="table" or type(t.mask)~="string" or #t.mask~=size or type(t.floors)~="string" or type(t.edges)~="string" or #t.edges%17~=0 then return false end
        bytes=bytes+#t.mask+#t.floors+#t.edges;count=count+1
        if bytes>8*1024*1024 or count>64 or #t.floors>=16777216-size then return false end
    end
    if count==0 then return false end
    self.directedTiles=self.directedTiles or {};self.directedTiles[pack.continent]=pack
    self:CancelKalimdorReview();return true
end
local function dry(pack,k,u)
    local t=pack.tiles[k];if not t or not integer(u,0,pack.n^2+#t.floors-1) then return false end
    if u<pack.n^2 then return bit(t.mask:byte(u+1),4)==1 end
    return t.floors:byte(u-pack.n^2+1)==1
end
local function pointAddress(pack,map,p)
    if type(p)~="table" or not finite(p.x) or not finite(p.y) then return end
    local x,y=math.floor(p.x*1e6+.5)/1e6,math.floor(p.y*1e6+.5)/1e6
    if math.abs(x-p.x)>1e-9 or math.abs(y-p.y)>1e-9 then return end
    local a=pack.points[("%d:%.6f,%.6f"):format(map,x,y)]
    if type(a)=="table" and dry(pack,a[1],a[2]) then return a end
end
function N:SearchDirectedTiles(pack,start,goal,limit,cooperative)
    if type(pack)~="table" or type(pack.tiles)~="table" or type(start)~="table" or type(goal)~="table" or not integer(limit,1,30000) then return nil,"endpoints" end
    if not dry(pack,start[1],start[2]) or not dry(pack,goal[1],goal[2]) then return nil,"endpoints" end
    local function key(k,u) return k*16777216+u end
    local first,last=key(start[1],start[2]),key(goal[1],goal[2]);local costs,heap={[first]=0},{}
    push(heap,{0,0,first});local expanded=0;local n,ny,nx=pack.n,pack.ny,pack.nx;local size=n*n;local clipped=false
    while #heap>0 do
        local p=pop(heap);local g,id=p[2],p[3]
        if costs[id]==g then
            if id==last then return g/4,"modeled" end
            if expanded>=limit then return nil,"limit" end
            expanded=expanded+1;if cooperative and expanded%48==0 then coroutine.yield() end
            local k,u=math.floor(id/16777216),id%16777216;local t=pack.tiles[k]
            local function relax(tk,v,c)
                if not pack.tiles[tk] then clipped=true;return end
                if not dry(pack,tk,v) then return end
                local q=key(tk,v);local ng=g+c
                if costs[q]==nil or ng<costs[q] then costs[q]=ng;push(heap,{ng,ng,q}) end
            end
            if u<size then
                local m=t.mask:byte(u+1);local cx,cy=math.floor((k-1)/ny),(k-1)%ny
                local x,y=math.floor(u/n),u%n
                for d,v in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do
                    if bit(m,d-1)==1 then
                        local xx,yy=x+v[1],y+v[2];local tx,ty=cx+math.floor(xx/n),cy+math.floor(yy/n)
                        if tx>=0 and tx<nx and ty>=0 and ty<ny then
                            local tk=tx*ny+ty+1;local cell=(xx%n)*n+yy%n;local dt=pack.tiles[tk]
                            if not dt then clipped=true elseif bit(dt.mask:byte(cell+1),(d-1)%2==0 and d or d-2)==1 then relax(tk,cell,pack.cost) end
                        end
                    end
                end
            end
            local s=t.edges;local lo,hi=0,#s/17
            while lo<hi do local mid=math.floor((lo+hi)/2);if u32(s,mid*17+1)<u then lo=mid+1 else hi=mid end end
            while lo<#s/17 do
                local i=lo*17+1;if u32(s,i)~=u then break end
                relax(u32(s,i+4),u32(s,i+8),u32(s,i+12));lo=lo+1
            end
        end
    end
    return nil,clipped and "limit" or "not_found"
end
function N:DirectedReviewAvailable(route)
    local c=type(route)=="table" and self:KalimdorCoverage(route.mapID)
    local pack=c and c.frame=="aligned" and self.directedTiles and self.directedTiles[c.continent]
    if not pack or type(route.points)~="table" then return end
    local a,b=route.points[1],route.points[2]
    if not pack or not self:ReviewablePair(a,b) or not self:BasePointEvidence(a.step,route.mapID,a.x,a.y) or not self:BasePointEvidence(b.step,route.mapID,b.x,b.y) then return end
    local start,goal=pointAddress(pack,route.mapID,a),pointAddress(pack,route.mapID,b)
    if start and goal then return pack,start,goal end
end
function N:ReviewDirectedLeg(route,done)
    local pack,start,goal=self:DirectedReviewAvailable(route);if not pack then return end
    self:CancelKalimdorReview()
    local state={key=self:KalimdorLegKey(route),source="native",directed=true,status="pending",done=done};self.kalimdorReview=state
    if InCombatLockdown and InCombatLockdown() then state.status="combat";return state end
    state.co=coroutine.create(function() return self:SearchDirectedTiles(pack,start,goal,14000,true) end)
    return state
end

-- Review every consecutive authored leg in the bounded preview. Missing
-- endpoints and skipped steps are explicit unknowns, never bridged silently.
function N:DirectedPreviewAddresses(route)
    local c=type(route)=="table" and self:KalimdorCoverage(route.mapID)
    local pack=c and c.frame=="aligned" and self.directedTiles and self.directedTiles[c.continent]
    if not pack or type(route.points)~="table" or not self:KalimdorLegKey(route) then return end
    local points,available={},0
    for i=1,math.min(8,#route.points) do
        local p=route.points[i];local item={}
        if type(p)=="table" then
            item.index=p.index
            item.linked=self:ReviewablePair(route.points[i-1],p)
            if number(p.index) and self:BasePointEvidence(p.step,route.mapID,p.x,p.y) then item.address=pointAddress(pack,route.mapID,p) end
        end
        points[i]=item
        local prev=points[i-1]
        if prev and prev.address and item.address and item.linked then available=available+1 end
    end
    if available>0 then return pack,points,available end
end
function N:ReviewDirectedPreview(route,done)
    local pack,points=self:DirectedPreviewAddresses(route);if not pack then return end
    self:CancelKalimdorReview()
    local state={key=self:KalimdorLegKey(route),previewKey=self:PreviewKey(route),source="native",directed=true,preview=true,status="pending",done=done,details={},legs=0,failed=0,total=#points-1,yards=0}
    self.kalimdorReview=state
    if InCombatLockdown and InCombatLockdown() then state.status="combat";state.done=nil;return state end
    state.co=coroutine.create(function()
        -- Cap total search work across all seven possible legs.
        local limit=math.floor(30000/state.total)
        for i=2,#points do
            local a,b=points[i-1],points[i]
            local d={from=a.index,to=b.index,status="endpoints"}
            if a.address and b.address and b.linked then
                local y,why=self:SearchDirectedTiles(pack,a.address,b.address,limit,true)
                d.status=why
                if why=="modeled" and number(y) and y>=0 then
                    d.yards=y;state.legs=state.legs+1;state.yards=state.yards+y
                else state.failed=state.failed+1 end
            else state.failed=state.failed+1 end
            state.details[#state.details+1]=d
            coroutine.yield()
        end
        return state.yards,state.failed==0 and "modeled" or "partial"
    end)
    return state
end

-- A single cooperative request serves measured walking costs for both guide
-- sequencing and the travel planner. Pending or unavailable costs stay nil.
function N:RuntimeCampaignCost(map, ax, ay, bx, by, peek)
    local bundled = self:DirectedCampaignCost(map, ax, ay, bx, by, peek)
    if bundled ~= nil then return bundled end
    if InCombatLockdown and InCombatLockdown() then return end
    local coverage = self:KalimdorCoverage(map)
    local pack = coverage and coverage.frame == "aligned" and self.directedTiles and self.directedTiles[coverage.continent]
    if not pack then return end
    local start = pointAddress(pack,map,{x=ax,y=ay})
    local goal = pointAddress(pack,map,{x=bx,y=by})
    if not start or not goal then return end
    local cache = self.campaignRuntime
    if not cache or cache.pack ~= pack then
        cache = {pack=pack, values={}, order={}}
        self.campaignRuntime = cache
    end
    local key = ("%d:%d:%d:%d"):format(start[1],start[2],goal[1],goal[2])
    if cache.values[key] ~= nil then return cache.values[key] or nil end
    if cache.job then return end
    cache.key = key
    cache.job = coroutine.create(function()
        return self:SearchDirectedTiles(pack,start,goal,12000,true)
    end)
end

function N:TickCampaignCost()
    local cache = self.campaignRuntime
    if not cache or not cache.job then return end
    if InCombatLockdown and InCombatLockdown() then cache.job = nil; return end
    local ok, yards, status = coroutine.resume(cache.job)
    if ok and coroutine.status(cache.job) ~= "dead" then return end
    cache.values[cache.key] = ok and status == "modeled" and yards or false
    cache.order[#cache.order+1] = cache.key
    if #cache.order > 128 then cache.values[table.remove(cache.order,1)] = nil end
    cache.job, cache.key = nil, nil
end

E:RegisterNavigationTask("campaignTerrainCost", .025, function()
    return N.campaignRuntime and N.campaignRuntime.job ~= nil
end, function() N:TickCampaignCost() end)

-- BEGIN CONDITIONAL CAMPAIGN FLOOR COSTS
-- conditionalFloorCosts: in the AetherGuide_TerrainEvidence module (Evidence("floorCosts")).
-- END CONDITIONAL CAMPAIGN FLOOR COSTS

-- Conditional evidence is intentionally separate from costs used in ordering,
-- route planning, and Hardcore guidance. The player's floor may differ.
function N:ConditionalFloorCost(map, ax, ay, bx, by)
    local coverage = self:KalimdorCoverage(map)
    if not coverage or coverage.frame ~= "aligned" then return end
    for _, v in ipairs({ax,ay,bx,by}) do
        if not finite(v) or math.abs(v * 1e6 - math.floor(v * 1e6 + .5)) > .001 then return end
    end
    if not finite(ax) or not finite(ay) or not finite(bx) or not finite(by) then return end
    local cost = Evidence("floorCosts")[("%d:%.6f,%.6f:%.6f,%.6f"):format(map,ax,ay,bx,by)]
    if cost then return cost[1]/4, cost[2]/4, cost[3] end
end

local nearbyCampaignApproaches={
    ["1413:0.445000,0.593000:0.478000,0.534000"]={0.444901,0.592969,0.477796,0.533148,705.75,false},
    ["1413:0.478000,0.534000:0.458000,0.766000"]={0.477796,0.533148,0.458059,0.766266,1783.0,false},
    ["1413:0.524000,0.117000:0.528000,0.104000"]={0.523849,0.116867,0.527138,0.103916,125.0,false},
    ["1413:0.528000,0.104000:0.524000,0.117000"]={0.527138,0.103916,0.523849,0.116867,124.0,false},
    ["1417:0.824000,0.345000:0.843000,0.309000"]={0.824653,0.344618,0.842014,0.311632,179.5,false},
    ["1418:0.258000,0.443000:0.340000,0.244000"]={0.258794,0.442211,0.340871,0.243719,1910.25,true},
    ["1418:0.340000,0.244000:0.415000,0.298000"]={0.340871,0.243719,0.414573,0.298995,1366.75,true},
    ["1422:0.387000,0.552000:0.474000,0.496000"]={0.38905,0.554506,0.473353,0.49782,472.25,false},
    ["1422:0.394000,0.668000:0.430000,0.701000"]={0.392926,0.669331,0.430717,0.701308,231.25,false},
    ["1422:0.430000,0.701000:0.394000,0.668000"]={0.430717,0.701308,0.392926,0.669331,235.75,false},
    ["1422:0.474000,0.496000:0.466000,0.429000"]={0.473353,0.49782,0.465601,0.429506,249.25,false},
    ["1422:0.474000,0.496000:0.478000,0.507000"]={0.473353,0.49782,0.480136,0.509448,83.0,false},
    ["1422:0.474000,0.496000:0.536000,0.647000"]={0.473353,0.49782,0.537306,0.646076,669.25,false},
    ["1422:0.536000,0.647000:0.474000,0.496000"]={0.537306,0.646076,0.473353,0.49782,669.25,false},
    ["1424:0.753000,0.415000:0.794000,0.442000"]={0.751953,0.413086,0.79362,0.44043,326.25,false},
    ["1424:0.794000,0.442000:0.798000,0.396000"]={0.79362,0.44043,0.797526,0.395508,116.25,false},
    ["1425:0.597000,0.778000:0.638000,0.723000"]={0.596861,0.778409,0.640152,0.723214,972.5,false},
    ["1434:0.283000,0.459000:0.275000,0.778000"]={0.283709,0.459354,0.275873,0.778649,1878.5,false},
    ["1434:0.283000,0.459000:0.321000,0.292000"]={0.283709,0.459354,0.320274,0.291871,2133.75,false},
    ["1434:0.431000,0.357000:0.340000,0.168000"]={0.429971,0.358472,0.339863,0.168462,1346.0,false},
    ["1434:0.455000,0.373000:0.283000,0.459000"]={0.455436,0.373164,0.283709,0.459354,1458.25,false},
    ["1436:0.380000,0.775000:0.562000,0.475000"]={0.381548,0.775893,0.5625,0.475893,1337.5,false},
    ["1436:0.556000,0.474000:0.380000,0.775000"]={0.556548,0.474107,0.381548,0.775893,1325.25,false},
    ["1440:0.348000,0.380000:0.407000,0.336000"]={0.34935,0.37832,0.407153,0.336043,668.5,false},
    ["1442:0.712000,0.950000:0.597000,0.915000"]={0.711177,0.950096,0.596843,0.915547,1107.75,false},
    ["1442:0.712000,0.950000:0.745000,0.978000"]={0.711177,0.950096,0.745307,0.978247,240.5,false},
    ["1442:0.735000,0.856000:0.712000,0.950000"]={0.735068,0.855406,0.711177,0.950096,443.25,false},
    ["1442:0.745000,0.978000:0.712000,0.950000"]={0.745307,0.978247,0.711177,0.950096,240.5,false},
    ["1443:0.382000,0.901000:0.397000,0.937000"]={0.382298,0.900626,0.3962,0.939541,2075.75,false},
    ["1443:0.397000,0.937000:0.708000,0.767000"]={0.3962,0.939541,0.7076,0.7672,3005.0,false},
    ["1444:0.680000,0.418000:0.769000,0.327000"]={0.681355,0.416817,0.768885,0.326888,1649.75,false},
    ["1444:0.697000,0.545000:0.680000,0.418000"]={0.696942,0.545414,0.681355,0.416817,724.25,false},
    ["1446:0.670000,0.239000:0.665000,0.223000"]={0.67029,0.237772,0.664855,0.223279,105.0,false},
    ["1446:0.670000,0.239000:0.665000,0.257000"]={0.67029,0.237772,0.664855,0.256793,124.0,false},
    ["1448:0.413000,0.853000:0.357000,0.676000"]={0.413406,0.853804,0.356884,0.675543,1125.5,false},
    ["1448:0.513000,0.816000:0.413000,0.853000"]={0.512681,0.815761,0.413406,0.853804,818.75,false},
}

-- A nearby graph path leaves the final approach unchecked.
function N:NearbyCampaignApproach(map, ax, ay, bx, by)
    local coverage = self:KalimdorCoverage(map)
    if not coverage or coverage.frame ~= "aligned" then return end
    if not finite(ax) or not finite(ay) or not finite(bx) or not finite(by) then return end
    for _, v in ipairs({ax,ay,bx,by}) do
        if math.abs(v * 1e6 - math.floor(v * 1e6 + .5)) > .001 then return end
    end
    return nearbyCampaignApproaches[("%d:%.6f,%.6f:%.6f,%.6f"):format(map,ax,ay,bx,by)]
end
