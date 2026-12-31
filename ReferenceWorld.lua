-- Native DEV5 reference data. No source data is treated as live-reviewed.
local E=AetherGuide
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)
local R={terrain={},gates={}}; E.ReferenceWorld=R
local L = E.L or setmetatable({}, {__index=function(_,k) return k end})
local function say(s) AetherGuide.Out("AetherGuide: "..s) end
local function faction() return UnitFactionGroup and UnitFactionGroup("player") or "Both" end
function R:Load(name)
    if not (C_AddOns and C_AddOns.LoadAddOn) then return false,"LoadAddOn unavailable" end
    if C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) then return true end
    if InCombatLockdown and InCombatLockdown() then return false,"leave combat first" end
    local ok,result,why=pcall(C_AddOns.LoadAddOn,name)
    return ok and not not result,ok and why or result
end
function R:RegisterTerrain(mid,n,rect,packed)
    if type(n)=="number" and n>=1 and #packed==n*n*3*8 then self.terrain[mid]={grid=n,rect=rect,packed=packed} end
end
function R:RegisterGates(mid,dest,nodes) self.gates[mid]=self.gates[mid] or {};self.gates[mid][dest]=nodes end
-- Region tokens are losslessly dictionary/RLE encoded. The cache keeps the
-- eight most recently used decoded maps (three in low-resource mode); the
-- least recently used one is dropped first. In-flight searches retain their
-- own zone object.
R.CACHE_SIZE,R.CACHE_SIZE_LOW=8,3
function R:CacheSize() return E.IsLowResource and E:IsLowResource() and self.CACHE_SIZE_LOW or self.CACHE_SIZE end
local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local values={};for i=1,#alphabet do values[alphabet:byte(i)]=i-1 end
function R:RegisterTerrainCompressed(mid,n,rect,dict,stream)
    assert(type(n)=="number" and n>=1 and n<=128 and n%1==0 and type(dict)=="string" and #dict%8==0 and #dict>0 and type(stream)=="string","invalid compressed terrain")
    self.terrain[mid]={grid=n,rect=rect,dict=dict,stream=stream}
end
-- Runs when you first need a map's terrain (twice as fast since 4.5: the
-- dictionary pieces are cut once and the stream is read with locals).
local byte,TILDE=string.byte,126
-- With slice, yields every slice pieces (ZoneReady unpacks a map a little
-- each frame in a coroutine).
local yield=coroutine and coroutine.yield
function R:DecodeTerrain(z,slice)
    local stream,dict=z.stream,z.dict
    local len,dictLen=#stream,#dict
    local out,n,i,total,pieces={},0,1,0,{};local expected=z.grid*z.grid*3
    while i<=len do
        local count=1
        if byte(stream,i)==TILDE then
            local a,b,c=byte(stream,i+1,i+3);a,b,c=values[a],values[b],values[c]
            count=a and b and c and a*4096+b*64+c;i=i+4
            if not count or count<3 then return nil end
        end
        local a,b,c=byte(stream,i,i+2);a,b,c=values[a],values[b],values[c]
        local id=a and b and c and a*4096+b*64+c;i=i+3
        if not id or (id+1)*8>dictLen or total+count>expected then return nil end
        total=total+count
        local piece=pieces[id];if not piece then piece=dict:sub(id*8+1,id*8+8);pieces[id]=piece end
        n=n+1;out[n]=count==1 and piece or piece:rep(count)
        if slice and n%slice==0 then yield() end
    end
    if total~=expected then return nil end
    return table.concat(out)
end
function R:Zone(mid)
    if not self.terrain[mid] and E.ReferenceMapPacks[mid] then self:Load(E.ReferenceMapPacks[mid]) end
    local z=self.terrain[mid];if not z or z.packed then return z end
    self.decoded=self.decoded or {};self.decodeClock=(self.decodeClock or 0)+1
    local entry=self.decoded[mid]
    if entry then entry.used=self.decodeClock;return entry.zone end
    if z.invalid then return nil end
    return self:Remember(mid,z,self:DecodeTerrain(z))
end
-- Keep an unpacked map in the cache (least recently used out first).
function R:Remember(mid,z,packed)
    if not packed then z.invalid=true;return nil end
    self.decoded=self.decoded or {};self.decodeClock=(self.decodeClock or 0)+1
    local zone={grid=z.grid,rect=z.rect,packed=packed}
    local limit=self:CacheSize()
    while true do
        local count,oldest,age=0,nil,math.huge
        for key,v in pairs(self.decoded) do count=count+1;if v.used<age then oldest,age=key,v.used end end
        if count<limit or not oldest then break end
        self.decoded[oldest]=nil
    end
    self.decoded[mid]={used=self.decodeClock,zone=zone};return zone
end
-- 10.1.2: the map's terrain if it's ready now, without unpacking it here.
-- Unpacking a map took long enough to stall a step change ("script ran too
-- long"), so the step line and the arrow ask with this: a map not unpacked
-- yet is unpacked a little each frame in the background, and done() runs
-- when it's ready so they can draw again. R:Zone still unpacks at once.
R.DECODE_SLICE=3000
function R:ZoneReady(mid,done)
    if not mid then return nil end
    local z=self.terrain[mid]
    if z and (z.packed or (self.decoded and self.decoded[mid])) then return self:Zone(mid) end
    if z and z.invalid then return nil end
    if not z and not (E.ReferenceMapPacks and E.ReferenceMapPacks[mid]) then return nil end
    if not (E.AddJob and coroutine and coroutine.create) then return self:Zone(mid) end
    -- Logging in: the login's own staged work first; the tracker draws again
    -- when it's done (Core.lua) and asks again then.
    if E.loginQuiet then return nil end
    self.waiting=self.waiting or {}
    local w=self.waiting[mid]
    if not w then w={};self.waiting[mid]=w end
    -- One notification per subscriber and map. Repeated tracker reads
    -- while decoding must not cause a burst of identical full redraws.
    if done and not w[done] then w[done]=true;w[#w+1]=done end
    if E.HasJob and E:HasJob("terrain "..mid) then return nil end
    local co
    local accepted=E:AddJob("terrain "..mid,function()
        if not co then
            local t=self.terrain[mid]
            if not t and E.ReferenceMapPacks[mid] then
                local name=E.ReferenceMapPacks[mid]
                if E.StageModule and E.GetModule and E:GetModule(name) then
                    if not E:StageModule(name) then return false end
                else self:Load(name) end
                t=self.terrain[mid]
            end
            if not t or t.invalid then return true end
            if t.packed or (self.decoded and self.decoded[mid]) then return true end
            co=coroutine.create(function() return self:DecodeTerrain(t,R.DECODE_SLICE) end)
            return false
        end
        local ok,packed=coroutine.resume(co)
        if not ok then error(packed,0) end
        if coroutine.status(co)~="dead" then return false end
        self:Remember(mid,self.terrain[mid],packed)
        return true
    end,{owner="referenceTerrain",oncePerFrame=true,noCombat=true,done=function()
        local list=self.waiting[mid];self.waiting[mid]=nil
        if self.decoded and self.decoded[mid] then for _,fn in ipairs(list or {}) do pcall(fn,mid) end end
    end})
    if not accepted then self.waiting[mid]=nil end
    return nil
end
function R:TerrainMemory()
    local n,bytes=0,0;for _,v in pairs(self.decoded or {}) do n=n+1;bytes=bytes+#v.zone.packed end
    return n,bytes
end
function R:Data(kind)
    local names={services="Services",risks="Risk",npcs="NPC",transport="Transport"}
    if not self[kind] and names[kind] then self:Load("AetherGuide_"..names[kind]) end
    return self[kind]
end
-- 10.1.2: true when a reference pack is loaded. If not, it's compiled a
-- chunk a frame in the background (all at once took long enough to stall the
-- tracker) and done() runs when it's in.
function R:DataReady(kind,done)
    local names={services="Services",risks="Risk",npcs="NPC",transport="Transport"}
    local name=names[kind]
    if self[kind] or not name then return true end
    name="AetherGuide_"..name
    if not (E.AddJob and E.StageModule and E.GetModule and E:GetModule(name)) then return true end
    if E.loginQuiet then return false end
    E:AddJob("data "..kind,function()
        if not E:StageModule(name) then return false end
        pcall(self.Load,self,name)
        return true
    end,{owner="referenceData",oncePerFrame=true,noCombat=true,done=function() if done then pcall(done) end end})
    return false
end
function R:Risk(q) local d=self:Data("risks"); return d and d[tonumber(q)] end
function R:NPC(id) local d=self:Data("npcs"); return d and d[tonumber(id)] end
function R:NPCSpawns(id,mid)
    local n=self:NPC(id);local out={}
    if n then for m,x,y in (n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do if not mid or tonumber(m)==mid then out[#out+1]={mapId=tonumber(m),x=tonumber(x),y=tonumber(y)} end end end
    return out
end
function R:Services(mid,kind,side,class)
    local d=self:Data("services"); local out={}
    for _,s in ipairs(d and d[mid] or {}) do
        if (not kind or kind==s[3]) and (s[4]=="" or s[4]=="Both" or s[4]==side) then
            if not class or s[3]~="trainer" or (s[7] or ""):lower():find(class:lower(),1,true) then out[#out+1]=s end
        end
    end
    return out
end
function R:Nearest(mid,x,y,kind,side,class)
    local best,dist
    for _,s in ipairs(self:Services(mid,kind,side,class)) do local d=(x-s[5]/100)^2+(y-s[6]/100)^2; if not dist or d<dist then best,dist=s,d end end
    return best
end
function R:PlayerPoint()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    local mid=C_Map.GetBestMapForUnit("player"); local p=mid and C_Map.GetPlayerMapPosition(mid,"player")
    if not p then return end
    local x,y=p.x,p.y; if p.GetXY then x,y=p:GetXY() end
    if type(x)=="number" and type(y)=="number" and x>=0 and x<=1 and y>=0 and y<=1 then return mid,x,y end
end
function R:TransportContext(ctx)
    local t=self:Data("transport"); if not t then return end
    local side=faction()
    -- No known taxi nodes means no usable flight edge. Ship approvals
    -- are independent and must still be evaluated for this character.
    local list,edges={},{}
    if ctx.taxi and ctx.taxi[1] then
        local mask=side=="Alliance" and 1 or side=="Horde" and 2 or 0
        local _,class; if UnitClass then _,class=UnitClass("player") end
        local allowed={}
        local money=GetMoney and GetMoney() or nil
        for _,n in ipairs(t.flightNodes) do if mask>0 and (n.factionMask==mask or n.factionMask==3) and (not n.class or n.class==class) and (n.continentId==0 or n.continentId==1 or n.continentId==2991) then allowed[n.id]=n end end
        local known={}
        for _,n in ipairs(ctx.taxi) do if n.id and allowed[n.id] then
            local ref=allowed[n.id]; if n.cont==ref.continentId and ((n.x-ref.worldX)^2+(n.y-ref.worldY)^2)<=250^2 then known[n.id]=true; list[#list+1]=n end
        end end
        for _,p in ipairs(t.flightPaths) do if known[p.from] and known[p.to] and p.accessReview==false and (p.factionMask==mask or p.factionMask==3) and money and p.copper<=money then
            edges[p.from]=edges[p.from] or {}; edges[p.from][p.to]={seconds=p.lengthYards/32+20,copper=p.copper}
        end end
    end
    -- Ships require per-character explicit review; directional, measured legs only.
    local ships={}; local approvals=AetherGuideCharDB and AetherGuideCharDB.referenceTransport or {}
    for i,p in ipairs(t.transportLegs) do local a=approvals[i]; if type(a)=="table" and a.faction==side and type(a.seconds)=="number" and a.seconds>0 then
        ships[#ships+1]={kind=p.kind,approx=true,directed=true,seconds=a.seconds,a={cont=p.from[1],x=p.from[2],y=p.from[3],name=p.name.." (departure)"},b={cont=p.to[1],x=p.to[2],y=p.to[3],name=p.name.." (arrival)"}}
    end end
    ctx.taxi,ctx.flightEdges,ctx.ships=list,edges,ships
    return ctx
end
function R:Enabled() return E:GetSetting("referenceNavigation")~=false end
E:RegisterSetting({key="referenceNavigation",section="map",default=true,label="Arrow follows the terrain",tooltip="Point the arrow along walkable ground and known flight paths, not in a straight line. It's a best guess: it doesn't see every obstacle and isn't a safe path for hardcore.",onChange=function() if E.ResetTravelHint then E:ResetTravelHint() end;if E.RouteLines then E.RouteLines:RefreshAll() end end})
-- "Warn about dangerous quests" (referenceRisk) is part of the danger score
-- setting since 5.0 (Registry.lua MERGED_SETTINGS): this line only shows
-- when the danger score itself isn't loaded.
-- "Vendors and trainers on the map" is ServicePins.lua since 9.0.
E:RegisterNoteLine("referenceRisk",function(step)
    if not step or not E:GetSetting("stepDanger") or not step.questId or step.questId<=0 then return end
    if E.StepDanger then return end -- the danger score (StepDanger.lua) says it
    local r=R:Risk(step.questId); if not r then return end
    local level=UnitLevel and UnitLevel("player") or 0
    if r.elite or (r.maxLevel and r.maxLevel>level+2) then return E:ColorText("warning",("Reference risk: %s%s. Unverified; inspect enemies."):format(r.elite and "possible elite " or "",r.maxLevel and ("level "..r.maxLevel) or "")) end
end,6)
E:RegisterNoteLine("experimentalNotice",function(_,g) if g and g.experimental then return E:ColorText("warning",L["Experimental: an unchecked leveling draft. Check each step yourself."]) end end,1)
E:RegisterSetting({key="experimentalRoutes",section="other",default=false,label="Show experimental 1-60 routes",tooltip="Early draft routes. They're never picked for you, and you take and hand in their quests yourself.",onChange=function(v)
    if v then R:Load("AetherGuide_Experimental") end
    if not v then local g=E:GetActiveGuide(); if g and g.experimental then AetherGuideCharDB.activeGuideId=nil; AetherGuideCharDB.stepIndex=1; E:FireEvent("STEP_CHANGED",nil,nil,1); if E.ResetTravelHint then E:ResetTravelHint() end end end
    E.registryRevision=E.registryRevision+1;E:FireEvent("GUIDES_CHANGED")
end})
function R:LoadExperimental(id)
    if not E:GetSetting("experimentalRoutes") or not E.ExperimentalGuideIDs[id] then return false end
    self:Load("AetherGuide_Experimental"); return E:GetGuide(id)~=nil
end
E:RegisterSlash("experimental",function(rest)
    local v=(rest or ""):lower():match("^%s*(.-)%s*$")
    if v=="enable" then E:SetSetting("experimentalRoutes",true); local ok,why=R:Load("AetherGuide_Experimental"); say(ok and L["Experimental routes are on. Pick one yourself in the guide menu (turn off the level filter if you need to)."] or L["Couldn't load the drafts: %s"]:format(tostring(why)))
    elseif v=="disable" then E:SetSetting("experimentalRoutes",false); say(L["Experimental routes are hidden. Pick a normal guide if you need one."])
    else say(L["/ag experimental enable || disable. The drafts haven't been checked in play."]) end
end,L["show or hide the experimental 1-60 routes (enable, disable)"])
E:RegisterSlash("world",function(rest)
    local cmd,arg,extra=(rest or ""):match("^%s*(%S*)%s*(%S*)%s*(.-)%s*$")
    if cmd=="npc" then local n=R:NPC(arg); say(n and (n.name.."; level "..tostring(n.minLevel).."-"..tostring(n.maxLevel)..(n.elite and "; elite" or "")..(n.rare and "; rare" or "").." (reference only)") or "NPC not found");if n then local mid=R:PlayerPoint();local points=R:NPCSpawns(arg,mid);for i=1,math.min(5,#points) do local p=points[i];say(("Spawn candidate map %d: %.2f, %.2f"):format(p.mapId,p.x,p.y)) end end
    elseif cmd=="risk" then local r=R:Risk(arg); say(r and ("quest "..arg..": "..#r.ids.." linked NPCs, max level "..tostring(r.maxLevel)..", possible elite "..tostring(r.elite)..", unresolved objectives "..r.unknown.."; not reviewed") or "No reference risk record")
    elseif cmd=="service" then local mid,x,y=R:PlayerPoint(); local cls=extra~="" and extra or nil; if arg=="innkeeper" then arg="inn" end; local s=mid and R:Nearest(mid,x,y,arg,faction(),cls); say(s and (s[2].." — "..s[3]..(" %.2f, %.2f (reference; check access)"):format(s[5],s[6])) or "No matching service on current map")
    elseif cmd=="gates" then local mid=R:PlayerPoint(); local dest=tonumber(arg); if not mid or not R:Zone(mid) then return say("Current terrain map unavailable") end
        local g=R.gates[mid] or {}; if dest then local nodes=g[dest] or {};say("Reference border candidates: "..#nodes.."; not confirmed walkable crossings.");local z=R:Zone(mid); for i=1,math.min(6,#nodes) do local x,y=E.TerrainNavigation:XY(z,nodes[i]);if x then say(("Map %d candidate: %.2f, %.2f"):format(mid,x*100,y*100)) end end
        else for m,nodes in pairs(g) do say("Map "..m..": "..#nodes.." border candidates (unverified)") end end
    elseif cmd=="ships" then local t=R:Data("transport"); for i,p in ipairs(t and t.transportLegs or {}) do say(i..": "..p.kind.." "..p.name.." from continent "..p.from[1]..(" (%.1f,%.1f)"):format(p.from[2],p.from[3]).." to "..p.to[1]..(" (%.1f,%.1f)"):format(p.to[2],p.to[3])) end
    elseif cmd=="approve" then local i,sec=tonumber(arg),tonumber(extra);local t=R:Data("transport");if i and t and t.transportLegs[i] and sec and sec>=1 and sec<=7200 and AetherGuideCharDB then AetherGuideCharDB.referenceTransport=AetherGuideCharDB.referenceTransport or {};AetherGuideCharDB.referenceTransport[i]={seconds=sec,faction=faction()};E:ResetTravelHint();say("Recorded your directional transport approval and measured seconds (including waiting). Not Hardcore reviewed.") else say("Use /ag world approve ID SECONDS after actually testing this leg.") end
    elseif cmd=="revoke" then if AetherGuideCharDB and AetherGuideCharDB.referenceTransport and tonumber(arg) then AetherGuideCharDB.referenceTransport[tonumber(arg)]=nil;E:ResetTravelHint() end
    else say("/ag world npc ID | risk QUESTID | service vendor|trainer|flight|inn [class] | gates [MAPID] | ships | approve ID SECONDS | revoke ID") end
end,"Query native reference databases and record tested transport legs",true)
