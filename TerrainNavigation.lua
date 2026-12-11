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
function N:Reset() self.job=nil;self.result=nil end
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
    local z=R:Zone(map);if not z then self:Reset();return nil end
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
