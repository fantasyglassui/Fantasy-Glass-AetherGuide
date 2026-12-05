-- Run from the AetherGuide addon folder. All coordinates, quest IDs and plans
-- come from the shipping data. Player and quest availability are fixtures.
AetherGuide={}
dofile("Registry.lua")
local E=AetherGuide
dofile("RouteCodec.lua")
dofile("GuideMapDimensions.lua")
dofile("GuideRouteMetrics.lua")
dofile("GuideReference.lua")
dofile("GuideQuality.lua")
dofile("GuideOptimization.lua")
local O=E.GuideOptimization
local guides={}
function E:RegisterGuide(g) if self.GuideHubCandidates[g.id] then guides[g.id]=g end end
function E:RegisterModule() end
function E:AddModuleChunk(_,_,src)
 if src:find("campaign_horde_silverpine_12_20",1,true) then assert((loadstring or load)(src))() end
end
for line in io.lines("AetherGuide.toc") do
 local file=line:match("^(AetherGuide_Starter/.-%.lua)")
 if file then dofile(file) end
end
dofile("../AetherGuide_Content/Modules/AetherGuide_Campaign_Campaign.lua")
local yes=function() return true end
local no=function() return false end
E.GetSetting=yes; E.IsStepApplicable=yes; E.IsStepSkipped=no; E.IsStepDone=no
E.QuestAvailability=function() return "ok" end
UnitLevel=function() return 60 end
C_QuestLog={IsQuestFlaggedCompleted=no,ReadyForTurnIn=yes}
local fixture
UnitFactionGroup=function() return fixture.guide.faction end
C_QuestLog.IsOnQuest=function() return fixture.action=="TURNIN" end
E.ReferenceWorld={PlayerPoint=function() return fixture.entry.map,fixture.entry.nx,fixture.entry.ny end}
local all={}
for id,plans in pairs(E.GuideHubCandidates) do
 local guide=assert(guides[id],id)
 for first,plan in pairs(plans) do
  all[#all+1]={guide=guide,first=first,order=plan[5],entry=O:Point(guide.steps[first-1]),action=guide.steps[first].action}
 end
end
table.sort(all,function(a,b)
 if a.guide.id==b.guide.id then return a.first<b.first end
 return a.guide.id<b.guide.id
end)
assert(#all==11)
local repetitions=50
local function trial()
 local total=0
 for _,f in ipairs(all) do
  fixture=f
  O.active=nil
  assert(O:Pick(f.guide,f.first,f.order,f.first)==f.order[1],f.guide.id)
  local start=os.clock()
  for i=1,repetitions do assert(O:Pick(f.guide,f.first,f.order,f.first)==f.order[1]) end
  total=total+os.clock()-start
 end
 return total*1000000/(#all*repetitions)
end
trial()
local values={}
for i=1,7 do collectgarbage("collect");values[i]=trial() end
table.sort(values)
print(("%d hubs, %d active calls per timed batch, 7 batches; median %.2f us/call (range %.2f..%.2f)"):format(#all,#all*repetitions,values[4],values[1],values[7]))
local cold={}
for pass=1,7 do
 collectgarbage("collect")
 local started=os.clock()
 for _,f in ipairs(all) do
  fixture=f
  for i=1,10 do
   O.active=nil
   assert(O:Pick(f.guide,f.first,f.order,f.first)==f.order[1])
  end
 end
 cold[pass]=(os.clock()-started)*1e6/(#all*10)
end
table.sort(cold)
print(("110 cold activations per batch, 7 batches; median %.2f us/call (range %.2f..%.2f)"):format(cold[4],cold[1],cold[7]))
-- Guard regressions for live state and changed payloads after activation.
fixture=all[1]
local f=fixture
local function pick() return O:Pick(f.guide,f.first,f.order,f.first) end
O.active=nil;assert(pick()==f.order[1])
local endpoint=f.guide.steps[f.first-1]
local note=endpoint.note
endpoint.note="changed";assert(pick()==nil);endpoint.note=note
assert(pick()==f.order[1]);endpoint.extra=true;assert(not pick());endpoint.extra=nil
assert(pick()==f.order[1]);E.IsStepSkipped=yes;assert(not pick());E.IsStepSkipped=no
assert(pick()==f.order[1]);InCombatLockdown=yes;assert(not pick());InCombatLockdown=nil
-- Exercise nested entry metadata with a matching custom fixture fingerprint.
local plan=E.GuideHubCandidates[f.guide.id][f.first]
local original=plan[4];endpoint.testMeta={v={false}}
plan[4]=O:Signature(f.guide,f.first,plan[1])
assert(pick()==f.order[1]);endpoint.testMeta.v[1]=true;assert(not pick())
endpoint.testMeta=nil;plan[4]=original
print("Active plan mutations and live gates passed")
