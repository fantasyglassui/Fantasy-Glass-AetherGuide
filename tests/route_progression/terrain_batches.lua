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
local O,N,R=E.GuideOptimization,E.TerrainNavigation,E.ReferenceWorld
local f=assert(io.open(TEST_DIR..'/terrain-batches.tsv','w'))
f:write('guide\tmap\tfirst\tlast\tstatus\tterrain_baseline\tterrain_candidate\tterrain_saving\torder\tsignature\n')
local total,valid,saved=0,0,0
local function sig(g,first,last)return assert(O:Signature(g,first,last)) end
for line in io.lines(TEST_DIR..'/route-batches.tsv') do
 local id,mid,first,last=line:match('^([^\t]+)\t(%d+)\t(%d+)\t(%d+)\t')
 if id then
  mid,first,last=tonumber(mid),tonumber(first),tonumber(last);total=total+1
  local g=assert(E:GetGuide(id));local entries=assert(O:Window(g,first));assert(entries[#entries].index==last)
  local z=R:Zone(mid);local cache={};local reason
  local function metric(a,b)
   if not z then reason='missing terrain map';return nil end
   local u,v=N:Locate(z,a.nx,a.ny),N:Locate(z,b.nx,b.ny)
   if not u or not v then reason='endpoint outside unambiguous dry region';return nil end
   if a.nx==b.nx and a.ny==b.ny then return 0 end
   if u==v then return N:Distance(z,a.nx,a.ny,b.nx,b.ny) end
   local k=math.min(u,v)..':'..math.max(u,v);local y=cache[k]
   if y==nil then local p,why=N:Search(z,u,v,false);if not p then reason=why or 'unknown path';return nil end;y=p.yards;cache[k]=y end
   local ux,uy=N:XY(z,u);local vx,vy=N:XY(z,v)
   return y+N:Distance(z,a.nx,a.ny,ux,uy)+N:Distance(z,b.nx,b.ny,vx,vy)
  end
  local p=O:Optimize(entries,O:Point(g.steps[first-1]),O:Point(g.steps[last+1]),metric)
  if p then
   local status=p.saving>=50 and 'terrain_reference_candidate' or 'no_material_terrain_gain'
   if p.saving>=50 then valid=valid+1;saved=saved+p.saving end
   f:write(table.concat({id,mid,first,last,status,('%.3f'):format(p.baseline),('%.3f'):format(p.optimized),('%.3f'):format(p.saving),table.concat(p.order,','),sig(g,first,last)},'\t'),'\n')
  else f:write(table.concat({id,mid,first,last,reason or 'unknown','','','','',''},'\t'),'\n') end
 end
end
f:close();print('Terrain batch audit',total,'candidate gains',valid,'yard savings',saved)
