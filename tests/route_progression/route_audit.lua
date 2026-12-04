-- Run in a fresh Lua state; use the existing 3.2 regression harness setup.
local function noop() end
local clock=1
function GetTime() return clock end
function UnitClass() return 'Warrior','WARRIOR' end
function UnitRace() return 'Human','Human' end
function UnitFactionGroup() return 'Alliance' end
function UnitLevel() return 20 end
function UnitName(unit) return unit=='party1' and 'Friend' or 'Tester' end
function CreateFrame() return setmetatable({}, {__index=function() return noop end}) end
function geterrorhandler() return function(e) print('EXPECTED DIAGNOSTIC',e) end end
local done,onquest={},{}
C_QuestLog={IsQuestFlaggedCompleted=function(q)return done[q] end,IsOnQuest=function(q)return onquest[q] end}
AetherGuideDB={smartOrder=false,autoWaypoint=false,deferCampaign=true}; AetherGuideCharDB={guideProgress={},skippedSteps={}}
local function loadAddon(name,file) assert(loadfile(ROOT..'/'..name..'/'..file))(name,{}) end
local function core(f) loadAddon('AetherGuide',f) end
for _,f in ipairs({'Registry.lua','Modules.lua','Core.lua','CampaignLoader.lua','GuideCatalog.lua','AdaptiveCatalog.lua','Development.lua','Theme.lua','ReferenceManifest.lua','ReferenceWorld.lua','TerrainNavigation.lua','Importer.lua','RouteCodec.lua','Branches.lua','Comms.lua','Party.lua','EndgameProgress.lua','AdaptiveProgress.lua','Adventure.lua','GuideReference.lua','GuidePointReference.lua','GuideQuality.lua','GuideEvidence.lua','GuideMapDimensions.lua','GuideRouteMetrics.lua','GuideGatheringMetrics.lua','GuideOptimization.lua'}) do core(f) end
local E=AetherGuide;local A=E.Adventure;E.ShowRouteNotice=noop
local function loadToc(name,modulesOnly)
 for line in io.lines(ROOT..'/'..name..'/'..name..'.toc') do line=line:gsub('\r$','');if line:match('%.lua$') and (not modulesOnly or line:match('^Modules/') or line:match('^AetherGuide_Starter/')) then loadAddon(name,line) end end
end
loadToc('AetherGuide',true);loadToc('AetherGuide_Content')

for _,name in ipairs(E.moduleOrder) do if name:match('^AetherGuide_') then assert(E:LoadModule(name),name) end end
local O=E.GuideOptimization
local out=assert(io.open(TEST_DIR..'/route-metrics.tsv','w'))
local plans=assert(io.open(TEST_DIR..'/route-batches.tsv','w'))
local all=assert(io.open(TEST_DIR..'/route-analysis-steps.tsv','w'))
local function cell(out,...)local a={};for i=1,select('#',...) do a[i]=tostring(select(i,...) or ''):gsub('[\t\r\n]',' ') end;out:write(table.concat(a,'\t'),'\n') end
cell(out,'guide','category','faction','steps','known_legs','unknown_legs','geometric_yards','candidate_batches','candidate_yards_saved','eligible','dynamic','quest_turnins','static_hub_windows')
cell(plans,'guide','map','first','last','action','baseline_yards','candidate_yards','saving_yards','order','points')
cell(all,'guide','index','action','quest','map','x','y','dynamic','step_id','note')
local n,steps,nb,totalSaving=0,0,0,0
for _,g in ipairs(E:GetOrderedGuides()) do
 local measured,unknown,yards,dynamic,turnins=0,0,0,0,0
 for i,s in ipairs(g.steps) do
  if s.gameWaypoint then dynamic=dynamic+1 end
  if s.action=='TURNIN' and s.questId and s.questId>0 then turnins=turnins+1 end
  local p=O:Point(s);cell(all,g.id,i,s.action,s.questId,s.zoneMapId,p and p.nx,p and p.ny,s.gameWaypoint and 1 or 0,s.stepId,s.note)
  if i>1 then
   local prev=g.steps[i-1];local a=O:Point(prev);local b=p
   local d=O:Distance(a,b)
   -- Unknown travel, flights, hearths and dynamic steps do not become walking estimates.
   if d and s.action~='FLY' and s.action~='HEARTH' and prev.action~='FLY' and prev.action~='HEARTH' then measured=measured+1;yards=yards+d else unknown=unknown+1 end
  end
 end
 local count,saving,windows,i=0,0,0,1
 while i<=#g.steps do
  local plan=O:StaticPlan(g,i)
  if plan then
   windows=windows+1
   if plan.saving>=50 then
    count=count+1;saving=saving+plan.saving
    local points={};for j=plan.first-1,plan.last+1 do local p=O:Point(g.steps[j]);points[#points+1]=('%d,%.7f,%.7f'):format(j,p.nx,p.ny) end
    cell(plans,g.id,plan.map,plan.first,plan.last,g.steps[i].action,('%.3f'):format(plan.baseline),('%.3f'):format(plan.optimized),('%.3f'):format(plan.saving),table.concat(plan.order,','),table.concat(points,';'))
    -- Skip the exit as well: disjoint fixed entry/exit windows prevent double counting.
    i=plan.last+2
   else i=i+1 end
  else i=i+1 end
 end
 cell(out,g.id,g.category,g.faction,#g.steps,measured,unknown,('%.3f'):format(yards),count,('%.3f'):format(saving),O:EligibleGuide(g) and 1 or 0,dynamic,turnins,windows)
 n=n+1;steps=steps+#g.steps;nb=nb+count;totalSaving=totalSaving+saving
end
out:close();plans:close();all:close();assert(n==331 and steps==62095);print('Audit guides',n,'steps',steps,'candidate windows',nb,'geometric yards saved',totalSaving)
