-- Offline-safe diagnostics: no guide mutations or gameplay actions.
local E=AetherGuide
local L=E.L or setmetatable({}, { __index = function(_, k) return k end })
local A={}; E.EngineeringAudit=A
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
function A:Guide(g)
 local out={steps=0,coordinates=0,invalidCoordinates=0,crossZone=0,localYards=0,unknownLegs=0,measured=0,adjacentDuplicates=0,missingReference=0}
 local prev,prevPoint
 for _,s in ipairs(g.steps or {}) do
  out.steps=out.steps+1
  local scale=(s.coordUnit or "percent")=="percent" and 100 or s.coordUnit=="normalized" and 1
  local valid=scale and finite(s.x) and finite(s.y) and s.x>=0 and s.x<=scale and s.y>=0 and s.y<=scale and s.zoneMapId~=nil
  local point=E.GuideOptimization and E.GuideOptimization:Point(s)
  if valid then out.coordinates=out.coordinates+1 elseif s.x~=nil or s.y~=nil then out.invalidCoordinates=out.invalidCoordinates+1 end
  if s.questId and not (E.GuideQuestReference and E.GuideQuestReference[s.questId]) then out.missingReference=out.missingReference+1 end
  if prev then
   if prev.zoneMapId and s.zoneMapId and prev.zoneMapId~=s.zoneMapId then out.crossZone=out.crossZone+1
   elseif point and prevPoint and point.map==prevPoint.map then
    out.localYards=out.localYards+E.GuideOptimization:Distance(prevPoint,point);out.measured=out.measured+1
   else out.unknownLegs=out.unknownLegs+1 end
   if E.StepContentFingerprint then local ok,x=pcall(E.StepContentFingerprint,E,prev);local ok2,y=pcall(E.StepContentFingerprint,E,s);if ok and ok2 and x~=nil and x==y then out.adjacentDuplicates=out.adjacentDuplicates+1 end end
  end
  prev=s;prevPoint=point
 end
 return out
end
-- Kept per guide until its steps, the guide list, the route or the loaded
-- reference data change (9.0 F04): a step edited in place changes the
-- guide's stamp (E:GuideStamp), a route revision E.routeContentRevision.
local cache=setmetatable({},{__mode="k"})
A.cache=cache
function A:GuideCached(g)
 if type(g)~="table" or type(g.steps)~="table" then return nil end
 local c=cache[g]
 local rev,reg,route=E.dataRevision or 0,E.registryRevision or 0,E.routeContentRevision or 0
 local stamp=E.GuideStamp and E:GuideStamp(g) or 0
 if not c or c.steps~=g.steps or c.len~=#g.steps or c.rev~=rev or c.reg~=reg or c.route~=route or c.stamp~=stamp then
  local ok,r=pcall(self.Guide,self,g);if not ok then return nil end
  c={steps=g.steps,len=#g.steps,rev=rev,reg=reg,route=route,stamp=stamp,r=r};cache[g]=c
 end
 return c.r
end
function A:Modules()
 local out={registered=0,ready=0,failed=0,sourceBytes=0,releasedSourceBytes=0,loadMs=0}
 for _,m in ipairs(E:ModuleHealth()) do out.registered=out.registered+1;if m.state=="ready" then out.ready=out.ready+1 elseif m.state=="failed" then out.failed=out.failed+1 end;out.sourceBytes=out.sourceBytes+(m.sourceBytes or 0);out.releasedSourceBytes=out.releasedSourceBytes+(m.releasedSourceBytes or 0);out.loadMs=out.loadMs+(m.durationMs or 0) end
 return out
end
E:RegisterSlash("engineeringaudit",function(rest)
 if rest=="start" then E.engineeringTiming=true;if E.ResetNavigationTiming then E:ResetNavigationTiming() end;E:Print(L["navigation timing started."]);return end
 if rest=="stop" then E.engineeringTiming=false end
 if E.NavigationTiming then for _,v in ipairs(E:NavigationTiming()) do AetherGuide.Out(("%s: %d calls; %.3f ms average; %.3f ms peak"):format(v.id,v.calls,v.totalMs/v.calls,v.maxMs)) end end
 local m=A:Modules();AetherGuide.Out(("AetherGuide: modules ready %d/%d; failed %d; deferred source %.2f MiB; measured load %.1f ms"):format(m.ready,m.registered,m.failed,m.sourceBytes/1048576,m.loadMs))
 local g=E:GetActiveGuide();if g then local r=A:Guide(g);AetherGuide.Out(("%s: %d steps; %d cross-zone legs; %.0f modeled local yards; %d unknown legs; %d coordinate warnings; %d adjacent duplicate candidates; %d steps without quest reference"):format(g.id,r.steps,r.crossZone,r.localYards,r.unknownLegs,r.invalidCoordinates,r.adjacentDuplicates,r.missingReference)) end
end,"timing and add-on load report (for testing)",true)

E:RegisterSlash("globalroute",function()
 local g=E:GetActiveGuide();if not g then return end
 local v=A:Guide(g);AetherGuide.Out(("%s: %.0f local modeled yards; %d cross-zone legs; %d unknown legs (not a verified path)"):format(g.id,v.localYards,v.crossZone,v.unknownLegs))
end,"straight-line distance of the current guide",true)
E:RegisterSlash("dungeoncoverage",function()
 local g=E:GetActiveGuide();if not g or not g.bosses or not E.DungeonLoot then return end
 local c=E.DungeonLoot:Coverage(g);AetherGuide.Out(("%s: %d bosses, %d reference-backed, %d observed, %d with neither; floor routes: %d"):format(g.id,c.bosses,c.reference,c.observed,c.missing,#((E.DungeonFloors or {})[g.instanceId] or {})))
end,"how many bosses here have a loot list",true)
-- 6.0 final #21-#23: the floor, loot/mechanic and profession data checks on
-- what's loaded (tools/pack_data_check.lua runs the same offline).
function A:DataChecks(which)
 local out={}
 local DD,DA,DL,PD=E.DungeonData,E.DungeonAtlas,E.DungeonLoot,E.ProfData
 local guides=DD and DD:Walkthroughs() or {}
 if (not which or which=="floors") and DA and DA.CheckFloors then out[#out+1]={"floors",DA.CheckFloors(E.DungeonFloors,guides),"missing"} end
 if (not which or which=="loot") and DL and DL.Check then out[#out+1]={"loot",DL.Check(guides,{pack=E.DungeonLootReference,byName=E.DungeonLootByEncounterName,extras=E.DungeonExtras}),"missing"} end
 if (not which or which=="professions") and PD and PD.CheckSequences then
  local r=PD.CheckSequences(E:GetAllGuides() or {},PD.data.recipes);r.summary=("%d guides, %d stages"):format(r.guides,r.stages);out[#out+1]={"professions",r,"unverified"}
 end
 return out
end
E:RegisterSlash("datacheck",function(rest)
 local which=(rest or ""):match("^%s*(%a+)")
 for _,c in ipairs(A:DataChecks(which)) do
  local r=c[2]
  AetherGuide.Out(("AetherGuide %s: %s; %d problems, %d %s"):format(c[1],r.summary or "",#r.problems,#(r[c[3]] or {}),c[3]))
  for i,line in ipairs(r.problems) do if i<=10 then AetherGuide.Out(("  problem: %s"):format(line)) end end
  for i,line in ipairs(r[c[3]] or {}) do if i<=10 then AetherGuide.Out(("  %s: %s"):format(c[3],line)) end end
 end
end,"floor, loot and profession data checks (/ag datacheck floors, loot or professions)",true)
