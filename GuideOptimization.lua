-- Bounded quest-hub optimizer. Uses directed dry-terrain evidence where available.
-- Never mutates a guide, auto-interacts, changes a saved anchor, or bypasses gates.
local E=AetherGuide
local L=E.L
local O={};E.GuideOptimization=O
-- Offline proposals for the current campaign layout. Pick checks the
-- complete window signature, current map, eligibility and live readiness.
local directedProposals={
 {"alt_alliance_duskwood_20_30",393,{397,1431,36.75,"data:193:495f6627:1f493f6a;data:196:5422398b:72b72626;data:183:0796352a:3019371d;data:193:71ef5c00:70124e57;data:183:7c13b444:219b2fca;data:185:3054e369:19874bc0;data:271:5108e381:4d93e141",{393,397,394,395,396}}},
 {"alt_alliance_duskwood_20_30",394,{397,1431,36.75,"data:196:5422398b:72b72626;data:183:0796352a:3019371d;data:193:71ef5c00:70124e57;data:183:7c13b444:219b2fca;data:185:3054e369:19874bc0;data:271:5108e381:4d93e141",{397,394,395,396}}},
 {"alt_horde_stonetalon_20_30",206,{207,1442,42.50,"data:179:0592f2b4:428a644c;data:180:3084985b:3eb45007;data:164:75077a75:0933ecbf;data:341:168378e7:0117acb2",{207,206}}},
 {"campaign_alliance_duskwood_20_30",393,{397,1431,36.75,"data:193:495f6627:1f493f6a;data:196:5422398b:72b72626;data:183:0796352a:3019371d;data:193:71ef5c00:70124e57;data:183:7c13b444:219b2fca;data:185:3054e369:19874bc0;data:271:5108e381:4d93e141",{393,397,394,395,396}}},
 {"campaign_alliance_duskwood_20_30",394,{397,1431,36.75,"data:196:5422398b:72b72626;data:183:0796352a:3019371d;data:193:71ef5c00:70124e57;data:183:7c13b444:219b2fca;data:185:3054e369:19874bc0;data:271:5108e381:4d93e141",{397,394,395,396}}},
 {"campaign_horde_scarlet_42_48",205,{206,1434,88.00,"data:183:760873b9:030b7a30;data:173:29b3ff44:1d61b8af;data:184:4775e722:34c08fa0;data:301:38a7575b:162e7607",{206,205}}},
 {"campaign_horde_stonetalon_20_30",207,{208,1442,42.50,"data:179:0592f2b4:428a644c;data:180:3084985b:3eb45007;data:164:75077a75:0933ecbf;data:341:168378e7:0117acb2",{208,207}}},
 {"speed_alliance_duskwood_20_30",395,{399,1431,36.75,"data:193:495f6627:1f493f6a;data:196:5422398b:72b72626;data:183:0796352a:3019371d;data:193:71ef5c00:70124e57;data:183:7c13b444:219b2fca;data:185:3054e369:19874bc0;data:271:5108e381:4d93e141",{395,399,396,397,398}}},
 {"speed_alliance_duskwood_20_30",396,{399,1431,36.75,"data:196:5422398b:72b72626;data:183:0796352a:3019371d;data:193:71ef5c00:70124e57;data:183:7c13b444:219b2fca;data:185:3054e369:19874bc0;data:271:5108e381:4d93e141",{399,396,397,398}}},
 {"speed_alliance_scarlet_42_48",170,{171,1434,88.00,"data:183:760873b9:030b7a30;data:173:29b3ff44:1d61b8af;data:184:4775e722:34c08fa0;data:301:38a7575b:162e7607",{171,170}}},
 {"speed_horde_stonetalon_20_30",368,{369,1440,43.25,"data:158:390f0ac7:659ca08b;data:159:4c191f71:1e370bae;data:178:73920745:5b34d8b9;data:213:55d354c0:4ad60fe0",{369,368}}},
}
E.GuideHubCandidates=E.GuideHubCandidates or {}
for _,row in ipairs(directedProposals) do
 local id,index,plan=row[1],row[2],row[3]
 local plans=E.GuideHubCandidates[id] or {}
 plan.directed=true
 plans[index]=plan
 E.GuideHubCandidates[id]=plans
end
local permitted={ACCEPT=true,TURNIN=true}
local ordinary={action=true,questId=true,zoneMapId=true,x=true,y=true,coordUnit=true,note=true,stepId=true,minLevel=true,radius=true,gameWaypoint=true,optional=true}
local function finite(x)return type(x)=='number' and x==x and x>=0 and x<math.huge end
local function int(x)return finite(x) and x>0 and x%1==0 end
local function call(fn,...) if type(fn)~='function' then return nil end;local ok,v=pcall(fn,...);if ok then return E.Plain(v) end end
function O:Point(s)
 if not s or s.gameWaypoint or not int(s.zoneMapId) or not finite(s.x) or not finite(s.y) then return nil end
 local scale=(s.coordUnit or 'percent')=='percent' and 100 or s.coordUnit=='normalized' and 1
 if not scale or s.x>scale or s.y>scale then return nil end
 local rect=(E.GuideMapDimensions or {})[s.zoneMapId];if not rect then return nil end
 return {map=s.zoneMapId,x=s.x/scale*rect[1],y=s.y/scale*rect[2],nx=s.x/scale,ny=s.y/scale}
end
function O:Distance(a,b)
 if not a or not b or a.map~=b.map then return nil end
 return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
end
function O:EligibleGuide(g)
 if not g or g.repeatable or g.experimental or g.imported or g.category=='Hardcore-safe route (12-60)' or g.category=='Hardcore duo route (12-60)' or g.category=='Group route (12-60)' then return false end
 local purpose,allowed=E:GuidePurpose(g)
 return allowed and (purpose=='starter' or purpose=='campaign' or purpose=='speed' or purpose=='alt')
end
function O:EligibleStep(s,g)
 if not s or not permitted[s.action] or not int(s.questId) or s.optional or not self:Point(s) then return false end
 for k,v in pairs(s) do if not ordinary[k] and v~=nil then return false end end
 local ref=E.GuideQuality and E.GuideQuality:Reference(s.questId)
 if not ref or (ref.side=='A' and g.faction~='Alliance') or (ref.side=='H' and g.faction~='Horde') then return false end
 if s.action=='ACCEPT' and #ref.pre>0 then return false end
 return true
end
-- Consecutive homogeneous steps only. A run stops at any unknown metadata,
-- condition, different action/map, duplicate quest, or six-step search cap.
function O:Window(g,first)
 if not self:EligibleGuide(g) or not self:EligibleStep(g.steps[first],g) then return nil end
 local steps=g.steps;local a=steps[first];local p=self:Point(a);local entries,seen={},{}
 for i=first,math.min(#steps,first+5) do local s=steps[i];local q=self:Point(s)
  if not self:EligibleStep(s,g) or s.action~=a.action or not q or q.map~=p.map or seen[s.questId] then break end
  seen[s.questId]=true;entries[#entries+1]={index=i,point=q,quest=s.questId}
 end
 if #entries<2 then return nil end
 return entries
end
-- Exhaustive path optimization, 2..6 tasks. Entry and exit fixed. Equal costs
-- preserve authored order. No combinatorial search beyond 720 permutations.
function O:Optimize(entries,entry,exit,metric)
 if not entries or #entries<2 or #entries>6 or not entry or not exit then return nil end
 metric=metric or function(a,b)return self:Distance(a,b)end
 local n=#entries;local p={entry};for _,v in ipairs(entries) do p[#p+1]=v.point end;p[#p+1]=exit
 local d={};for i=1,#p do d[i]={};for j=1,#p do local v=metric(p[i],p[j]);if not finite(v) then return nil end;d[i][j]=v end end
 local base=0;for i=1,#p-1 do base=base+d[i][i+1] end
 local best=base;local order={};for i=1,n do order[i]=entries[i].index end
 local path,used={},{}
 local function visit(depth,prev,cost)
  if cost>=best then return end
  if depth>n then local v=cost+d[prev][n+2];if v<best-1e-7 then best=v;for k=1,n do order[k]=entries[path[k]].index end end;return end
  for i=1,n do if not used[i] then used[i]=true;path[depth]=i;visit(depth+1,i+1,cost+d[prev][i+1]);used[i]=nil end end
 end
 visit(1,1,0)
 return {baseline=base,optimized=best,saving=base-best,order=order,map=entry.map,first=entries[1].index,last=entries[n].index}
end
-- Only compare paths with the same endpoints and fully known directed legs.
-- A missing reverse link never borrows the forward cost.
function O:DirectedHub(entries, entry, exit)
 local nav=E.TerrainNavigation
 if not nav or not nav.DirectedCampaignCost or not entry or not exit or not entries or #entries<2 or #entries>6 then return end
 local edges={}
 local function cost(a,b)
  if not a or not b or a.map~=b.map or a.map~=entry.map then return end
  edges[a]=edges[a] or {}
  if edges[a][b]==nil then
   local measure = nav.RuntimeCampaignCost or nav.DirectedCampaignCost
   local d=measure(nav,a.map,a.nx,a.ny,b.nx,b.ny)
   edges[a][b]=finite(d) and d or false
  end
  return edges[a][b] or nil
 end
 local base,prev=0,entry
 for _,e in ipairs(entries) do
  local d=cost(prev,e.point)
  if not d then return end
  base,prev=base+d,e.point
 end
 local final=cost(prev,exit)
 if not final then return end
 base=base+final
 local best,order,used,path=base,{}, {}, {}
 for k,e in ipairs(entries) do order[k]=e.index end
 local function visit(p,n,total)
  if total>=best then return end
  if n>#entries then
   local d=cost(p,exit)
   if d and total+d<best-0.000001 then
    best=total+d
    for j=1,#entries do order[j]=path[j] end
   end
   return
  end
  for k,e in ipairs(entries) do
   if not used[k] then
    local d=cost(p,e.point)
    if d then
     path[n],used[k]=e.index,true
     visit(e.point,n+1,total+d)
     used[k]=nil
    end
   end
  end
 end
 visit(entry,1,0)
 return {baseline=base,optimized=best,saving=base-best,order=order,map=entry.map,first=entries[1].index,last=entries[#entries].index,directed=true}
end
function O:StaticPlan(g,first)
 local entries=self:Window(g,first);if not entries then return nil end
 local entry,exit=self:Point(g.steps[first-1]),self:Point(g.steps[entries[#entries].index+1])
 return self:DirectedHub(entries,entry,exit) or self:Optimize(entries,entry,exit)
end
function O:LiveReady(g,e)
 local s=g.steps[e.index];if not self:EligibleStep(s,g) or not E:IsStepApplicable(s) or E:IsStepSkipped(g.id,e.index) or E:IsStepDone(g,e.index) then return false end
 local faction=call(UnitFactionGroup,'player');if faction~=g.faction then return false end
 if s.action=='ACCEPT' then
  if call(C_QuestLog and C_QuestLog.IsOnQuest,s.questId)~=false or call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted,s.questId)~=false then return false end
  local ref=E.GuideQuality:Reference(s.questId);local level=call(UnitLevel,'player')
  return finite(level) and level>=(ref.level or math.huge) and E:QuestAvailability(s,g)=='ok'
 end
 if call(C_QuestLog and C_QuestLog.IsOnQuest,s.questId)~=true then return false end
 return call(C_QuestLog and (C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete),s.questId)==true
end
function O:LivePlan(g,anchor)
 if E.IsHardcoreProfile and E:IsHardcoreProfile(g) then return nil end
 local entries=self:Window(g,anchor);if not entries then return nil end
 local last=entries[#entries].index;local exit=self:Point(g.steps[last+1]);if not exit then return nil end
 local R=E.ReferenceWorld;local map,x,y;if R then map,x,y=R:PlayerPoint() end
 local dim=map and E.GuideMapDimensions[map];if not dim or not finite(x) or not finite(y) or x>1 or y>1 then return nil end
 for _,e in ipairs(entries) do if not self:LiveReady(g,e) then return nil end end
 return self:Optimize(entries,{map=map,x=x*dim[1],y=y*dim[2]},exit)
end
-- The precomputed terrain plan is only a reference proposal. Revalidate the
-- exact step payloads and live readiness; keep authored order if anything differs.
function O:Signature(g,first,last)
 local parts={};for i=first-1,last+1 do local s=g.steps[i];if not s then return nil end;local copy={};for k,v in pairs(s) do if k~='stepId' then copy[k]=v end end;parts[#parts+1]=E:StableStepIdentity(copy) end
 return table.concat(parts,';')
end
-- After the published signature matches, keep the small active window as data.
-- Endpoints may contain nested metadata; check it even after an in-place edit.
local function snapshot(value, step)
 if type(value) ~= "table" then return value end
 local copy = {}
 for key, child in pairs(value) do
  if not step or key ~= "stepId" then copy[key] = snapshot(child) end
 end
 return copy
end

local function matches(value, saved, step)
 if type(saved) ~= "table" then return value == saved end
 if type(value) ~= "table" then return false end
 for key, child in pairs(saved) do
  if not matches(value[key], child) then return false end
 end
 for key in pairs(value) do
  if (not step or key ~= "stepId") and saved[key] == nil then return false end
 end
 return true
end

function O:Completed(s)
 if s.action=='ACCEPT' and call(C_QuestLog and C_QuestLog.IsOnQuest,s.questId)==true then return true end
 return call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted,s.questId)==true
end
function O:Pick(g,anchor,candidates,current)
 local function clear() self.active=nil;return nil end
 local a=self.active
 if a and (a.guide~=g or anchor<a.first or anchor>a.plan[1]) then self.active=nil;a=nil end
 local plans=g and E.GuideHubCandidates and E.GuideHubCandidates[g.id]
 local plan=plans and plans[anchor]
 if not a and (current~=anchor or #candidates<2) then return nil end
 if not E:GetSetting('optimizedQuestHubs') or not self:EligibleGuide(g) or (E.IsHardcoreProfile and E:IsHardcoreProfile(g)) or (InCombatLockdown and InCombatLockdown()) then return clear() end
 local R=E.ReferenceWorld;local map,x,y;if R then map,x,y=R:PlayerPoint() end
 local dim=map and E.GuideMapDimensions[map];if not dim or not finite(x) or not finite(y) or x>1 or y>1 then return clear() end
 if a and map~=a.plan[2] then a=nil;self.active=nil end
 if not a then
  if current~=anchor or (plan and map~=plan[2]) then return nil end
  local entry = self:Point(g.steps[anchor-1])
  local player = {map=map,x=x*dim[1],y=y*dim[2]}
  local distance = self:Distance(entry,player)
  if not distance or distance>60 then return nil end
  local entries = self:Window(g,anchor)
  if not entries then return nil end
  local last = entries[#entries].index
  if plan and (last~=plan[1] or self:Signature(g,anchor,last)~=plan[4]) then return nil end
  for _, item in ipairs(entries) do
   if not self:LiveReady(g,item) then return nil end
  end
  local directed = self:DirectedHub(entries,entry,self:Point(g.steps[last+1]))
  if (not plan or plan.directed) and (not directed or directed.saving<=0) then return clear() end
  if directed then plan={last,map,directed.saving,nil,directed.order} end
  a={guide=g,first=anchor,plan=plan,steps={},directed=directed}
  for i=anchor-1,plan[1]+1 do a.steps[i]=snapshot(g.steps[i],true) end
  self.active=a
 else
  for i=a.first-1,a.plan[1]+1 do
   if not matches(g.steps[i],a.steps[i],true) then return clear() end
  end
 end
 local allowed={};for _,i in ipairs(candidates) do allowed[i]=true end
 local nextIndex
 for _,i in ipairs(a.plan[5]) do
  local s=g.steps[i]
  if E:IsStepSkipped(g.id,i) or not E:IsStepApplicable(s) then return clear() end
  if not self:Completed(s) then
   if i<anchor or not allowed[i] or not self:LiveReady(g,{index=i}) then return clear() end
   nextIndex=nextIndex or i
  end
 end
 if not nextIndex then return clear() end
 return nextIndex
end
-- Attribution uses complete opt-in calibration sessions and adjacent samples
-- with the same guide ID. Cross-guide intervals, unsupported jumps, truncated
-- logs and other client builds are excluded. Wall-clock time includes idle.
function O:ObservedPace(g,sessions,build)
 if not g or not build then return nil end
 local seconds,xp,count,used=0,0,0,0
 for _,s in ipairs(type(sessions)=='table' and sessions or {}) do
  local t=type(s)=='table' and s.samples or nil
  if type(s)=='table' and s.complete==true and tostring(s.build)==tostring(build) and type(t)=='table' and #t>=2 and type(t[1])=='table' and type(t[#t])=='table' and t[1].kind=='start' and t[#t].kind=='stop' then
   local included=false
   for i=2,#t do local a,b=t[i-1],t[i]
    if type(a)=='table' and type(b)=='table' and a.guideId==g.id and b.guideId==g.id and int(a.stepIndex) and int(b.stepIndex) and a.stepIndex<=#g.steps and b.stepIndex<=#g.steps and finite(a.t) and finite(b.t) and b.t>a.t and int(a.level) and int(b.level) and finite(a.xp) and finite(b.xp) and finite(a.xpMax) and finite(b.xpMax) and a.xp<=a.xpMax and b.xp<=b.xpMax then
     local delta
     if b.level==a.level and a.xpMax==b.xpMax and b.xp>=a.xp then delta=b.xp-a.xp
     elseif b.level==a.level+1 and a.xpMax>0 then delta=a.xpMax-a.xp+b.xp end
     if finite(delta) then seconds=seconds+b.t-a.t;xp=xp+delta;count=count+1;included=true end
    end
   end
   if included then used=used+1 end
  end
 end
 if seconds<120 then return nil end
 return {seconds=seconds,xp=xp,rate=xp*3600/seconds,sessions=used,intervals=count}
end
function O:Rows(g,anchor)
 local rows={};local function add(t,fn,tip)rows[#rows+1]={text=t,onClick=fn,tooltip=tip} end
 if not g then add(L['Pick a guide first.']);return rows end
 add(g.title);add(L['Route shape from map distances and rough terrain. Not a promise of safety or XP an hour.'])
 add((L['Quest-hub focus: %s']):format(E:GetSetting('optimizedQuestHubs') and L['On'] or L['Off']),function() E:SetSetting('optimizedQuestHubs',not E:GetSetting('optimizedQuestHubs'));E.Adaptive:Open('routeopt') end,L['Needs smart order. In a checked quest hub, when you\'re at its entrance and have its quests, the arrow takes the hub\'s quests in the shortest order. Nothing is accepted or walked for you.'])
 local stats=E.GuideRouteMetrics and E.GuideRouteMetrics[g.id]
 if stats then
  add((L['Checked: %d legs measured, %d not measured, %d could be shorter']):format(stats[1],stats[2],stats[3]))
  if stats[1]>0 then add((L['Distance of the measured legs: %.0f yards']):format(stats[4])) end
  add((L['Quest hubs that could be shorter: %d, saving about %.0f yards']):format(stats[6],stats[7]))
  if stats[10]>0 then add((L['Quest XP: about %d from %d/%d hand-ins (%d estimated)']):format(stats[8],stats[9],stats[10],stats[11]),nil,L['Listed XP, not what you\'ll get: it doesn\'t count quests you\'ve done, path choices or lower XP at higher level.']) end
 end
 -- No terrain audit for this guide: worked out from its steps instead
 -- (straight lines between steps on the same map; trips between maps not counted).
 if not stats and not g.imported and E.EngineeringAudit then
  local r=E.EngineeringAudit:GuideCached(g)
  if r and r.measured>0 then add((L['Distance of the measured legs: %.0f yards']):format(r.localYards)) end
 end
 local build=GetBuildInfo and select(2,GetBuildInfo());local pace=self:ObservedPace(g,AetherGuideCalibrationDB and AetherGuideCalibrationDB.sessions,build)
 if pace then add((L['Your pace here: %.0f XP an hour · %d XP · %.1f minutes · %d sessions']):format(pace.rate,pace.xp,pace.seconds/60,pace.sessions),nil,L['From your /agcal sessions on this game version. Time includes breaks. Not a forecast.'])
 else add(L['Not enough timing yet. Use /agcal start and /agcal stop while you follow this guide.']) end
 local loop=(E.GuideGatheringMetrics or {})[g.id]
 if loop then add((L['Shorter gathering loop: from %.0f to %.0f yards (%.0f fewer)']):format(loop[1],loop[2],loop[3]));add((L['Stops in this order: %s, then back to stop 1']):format(table.concat(loop[4],', ')),nil,L['A suggestion only: it doesn\'t know about nodes, respawns, skill or enemies. The guide\'s loop isn\'t changed.']) end
 if not self:EligibleGuide(g) then add(L['This guide keeps its written order.']);return rows end
 local p=self:LivePlan(g,anchor or 1);if p then add((L['Shorter order here: steps %s, about %.0f yards less']):format(table.concat(p.order,', '),p.saving)) else add(L['No shorter order from where you are.']) end
 local plans=(E.GuideHubCandidates or {})[g.id] or {};local ids={};for i in pairs(plans) do if i>=(anchor or 1) then ids[#ids+1]=i end end;table.sort(ids);for k,i in ipairs(ids) do if k>8 then break end;local v=plans[i];add((L['Steps %d–%d: %s, about %.0f yards less']):format(i,v[1],table.concat(v[5],', '),v[3]),nil,L['From our map data. Not checked in game, and not for Hardcore.']) end
 local n=0;for i=anchor or 1,math.min(#g.steps,(anchor or 1)+80) do local plan=self:StaticPlan(g,i);if plan and plan.saving>=50 then add((L['Steps %d–%d: %.0f yards shorter in the order %s']):format(plan.first,plan.last,plan.saving,table.concat(plan.order,', ')),nil,L['A suggestion only: check quest order and terrain yourself.']);n=n+1;if n>=8 then break end end end
 return rows
end
E:RegisterSetting({key='optimizedQuestHubs',section='quests',default=false,label='Quest-hub focus',tooltip='In leveling guides, once you\'re at a checked quest hub with its quests, the arrow takes them in the shortest order. Needs smart order. Never on Hardcore.'})
E:RegisterSlash('routeopt',function()E.Adaptive:Open('routeopt')end,'see the route\'s shape and the quest-hub focus setting')

-- Source-backed endpoint differences detected in experimental and production
-- variants. The experimental overlay fixes exact authored rows. Other guides
-- preserve existing identities and show the discrepancy instead of rerouting.
local endpointReview={
 ['96529:TURNIN']={1453,78.3,70.7,'Master Mathias Shaw','Stormwind City'},
 ['96676:ACCEPT']={1453,78.3,70.7,'Master Mathias Shaw','Stormwind City'},
 ['96676:TURNIN']={2482,43.9,37.8,'Johun "Punchy" Dillas','Mount Hyjal'},
 ['97001:TURNIN']={1458,54.7,38.8,'Abigail Sawyer','Undercity'},
 ['97007:TURNIN']={1458,54.7,38.8,'Abigail Sawyer','Undercity'},
}
function O:EndpointReview(s,g)
 if not s or not g or not s.questId then return nil end
 local p=endpointReview[tostring(s.questId)..':'..tostring(s.action)];if not p then return nil end
 local ref=E.GuideQuality and E.GuideQuality:Reference(s.questId)
 if not ref or (ref.side=='A' and g.faction~='Alliance') or (ref.side=='H' and g.faction~='Horde') then return nil end
 local scale=s.coordUnit=='normalized' and 100 or 1
 if s.zoneMapId==p[1] and finite(s.x) and finite(s.y) and math.sqrt((s.x*scale-p[2])^2+(s.y*scale-p[3])^2)<=.5 then return nil end
 return p
end
E:RegisterNoteLine('routeEndpointReview',function(s,g)
 if not E:GetSetting('guideQualityNotes') then return nil end
 local p=O:EndpointReview(s,g);if p then return (L['Our data has this NPC elsewhere: %s, %s (%.1f, %.1f). Check your quest log before you go.']):format(p[4],p[5],p[2],p[3]) end
end,57)
