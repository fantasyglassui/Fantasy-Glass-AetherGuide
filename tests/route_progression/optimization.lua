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
local count=0
local function test(n,fn)fn();count=count+1;print('PASS 3.5 '..n)end
local function p(x,y,map)return {x=x,y=y,map=map or 1}end
local function task(i,x,y)return {index=i,point=p(x,y)}end
local function close(a,b)assert(math.abs(a-b)<1e-5,tostring(a)..' != '..tostring(b))end
test('bounded exact fixed-endpoint optimizer and stable equal order',function()
 local a=O:Optimize({task(2,9,0),task(3,2,0)},p(0,0),p(10,0));close(a.baseline,24);close(a.optimized,10);assert(a.order[1]==3 and a.order[2]==2)
 local b=O:Optimize({task(2,2,0),task(3,2,0)},p(0,0),p(10,0));assert(b.order[1]==2 and b.saving==0)
 assert(not O:Optimize({task(2,1,0),task(3,2,0)},p(0,0),p(10,0,2)))
end)
local g=assert(E:GetGuide('starter_alliance_dunmorogh_1_12'));local first,last=26,27;local plan=E.GuideHubCandidates[g.id][first]
local R=E.ReferenceWorld;local savedPoint=R.PlayerPoint
local function setup()
 E:SelectGuide(g.id,first);E.holdFocus=false;E:SetSetting('smartOrder',true);E:SetSetting('optimizedQuestHubs',true);E.passedPoint[g.id]=0;O.active=nil
 local entry=O:Point(g.steps[first-1]);R.PlayerPoint=function()return entry.map,entry.nx,entry.ny end
 C_QuestLog.IsOnQuest=function(q)return onquest[q]==true end;C_QuestLog.IsQuestFlaggedCompleted=function(q)return done[q]==true end
 for _,i in ipairs({first,last})do done[g.steps[i].questId]=nil;onquest[g.steps[i].questId]=nil end
end
test('all 331 metrics and all 10 terrain batch signatures match exact staged guides',function()
 local n,total=0,0;for id,s in pairs(E.GuideRouteMetrics) do n=n+1;local actual=assert(E:GetGuide(id));assert(s[1]+s[2]==#actual.steps-1,id);total=total+s[6] end;assert(n==331 and total==10)
 for id,entries in pairs(E.GuideHubCandidates)do local gg=E:GetGuide(id);for i,v in pairs(entries)do assert(O:Signature(gg,i,v[1])==v[4]);local seen={};for _,j in ipairs(v[5])do assert(j>=i and j<=v[1] and not seen[j]);seen[j]=true end;assert(#v[5]==v[1]-i+1) end end
end)
test('eligibility rejects conditions, dynamic points, side guides, Hardcore and group guides',function()
 local s=g.steps[first];assert(O:EligibleStep(s,g));local copy={};for k,v in pairs(s)do copy[k]=v end;copy.pre={123};assert(not O:EligibleStep(copy,g));copy.pre=nil;copy.gameWaypoint=true;assert(not O:EligibleStep(copy,g))
 assert(not O:EligibleGuide(E:GetGuide('gold_alliance_10_20')));assert(not O:EligibleGuide({category='Hardcore-safe route (12-60)'}));assert(not O:EligibleGuide({category='Group route (12-60)'}))
end)
test('terrain optimization is opt-in, same map, near entry and requires known flags',function()
 setup();E:SetSetting('optimizedQuestHubs',false);assert(not O:Pick(g,first,{first,last},first));E:SetSetting('optimizedQuestHubs',true)
 local old=C_QuestLog.IsOnQuest;C_QuestLog.IsOnQuest=function()return nil end;assert(not O:Pick(g,first,{first,last},first));C_QuestLog.IsOnQuest=old
 R.PlayerPoint=function()return 999999,.5,.5 end;assert(not O:Pick(g,first,{first,last},first));setup();assert(not O:Pick(g,first,{first},first));O.active=nil;assert(O:Pick(g,first,{first,last},first)==last)
end)
test('changed coordinates invalidate precomputed terrain plan even with explicit step id',function()
 setup();local s=g.steps[first];local x=s.x;s.x=x+.1;assert(not O:Pick(g,first,{first,last},first));s.x=x;assert(O:Pick(g,first,{first,last},first)==last)
end)
test('batch retains authored anchor and returns to unfinished earlier pickup',function()
 setup();local old=E.GetDistanceToStep;E.GetDistanceToStep=function(_,s)return s==g.steps[first] and 10 or 200 end
 E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==last and AetherGuideCharDB.guideProgress[g.id]==first)
 onquest[g.steps[last].questId]=true;E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==first and AetherGuideCharDB.guideProgress[g.id]==first)
 onquest[g.steps[last].questId]=nil;E.GetDistanceToStep=old;O.active=nil
end)
test('manual Next on alternate focus does not pass earlier pickup',function()
 setup();local old=E.GetDistanceToStep;E.GetDistanceToStep=function(_,s)return s==g.steps[first] and 10 or 200 end;E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==last);E:NextStep();assert(AetherGuideCharDB.guideProgress[g.id]==first);assert(AetherGuideCharDB.stepIndex==first and not E:IsStepSkipped(g.id,last));AetherGuideCharDB.skippedSteps[g.id]=nil;E.GetDistanceToStep=old;O.active=nil
end)
test('disabling smart order returns focus to authored anchor',function()
 setup();AetherGuideCharDB.stepIndex=last;E:SetSetting('smartOrder',false);E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==first and AetherGuideCharDB.guideProgress[g.id]==first);O.active=nil
end)
test('non-quest actions are hard smart-order barriers and side content stays ordered',function()
 local q1,q2=99991,99992;local a={id='route_barrier_test',title='Test',category='Starter Zones (Free)',faction='Alliance',steps={{action='ACCEPT',questId=q1,zoneMapId=1426,x=10,y=10},{action='CHECKLIST',note='Confirm actual action'},{action='ACCEPT',questId=q2,zoneMapId=1426,x=11,y=10}}};E:RegisterGuide(a);E:SelectGuide(a.id,1);E.holdFocus=false;E:SetSetting('smartOrder',true);E:SetSetting('optimizedQuestHubs',false);local old=E.GetDistanceToStep;E.GetDistanceToStep=function(_,s)return s.questId==q2 and 0 or 100 end;E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==1);E.GetDistanceToStep=old;E:UnregisterGuide(a.id);E:SelectGuide('pack_dc_class_warrior_alliance',1);assert(not E:IsSmartOrderOn())
end)
test('guide pace attributes only valid complete same-build same-guide intervals',function()
 local function sample(t,kind,id,level,xp,max)return {t=t,kind=kind,guideId=id,stepIndex=1,level=level,xp=xp,xpMax=max}end
 local valid={build='A',complete=true,samples={sample(0,'start',g.id,1,50,400),sample(60,'xp',g.id,1,250,400),sample(120,'xp',g.id,2,50,900),sample(180,'stop',g.id,2,150,900)}}
 local other={build='B',complete=true,samples=valid.samples};local incomplete={build='A',complete=false,samples=valid.samples};local cross={build='A',complete=true,samples={sample(0,'start',g.id,1,0,400),sample(60,'guide-step','other',1,100,400),sample(120,'stop',g.id,1,200,400)}}
 local r=assert(O:ObservedPace(g,{valid,other,incomplete,cross},'A'));assert(r.xp==500 and r.seconds==180 and r.sessions==1);close(r.rate,10000);assert(not O:ObservedPace(g,{cross},'A'))
end)
test('calibration records guide and step without character identifier',function()
 SlashCmdList={};UnitXP=function()return 100 end;UnitXPMax=function()return 900 end;GetBuildInfo=function()return 'test','fixture' end;AetherGuideCalibrationDB=nil;R.PlayerPoint=savedPoint;E:SelectGuide(g.id,first);core('Calibration.lua');SlashCmdList.AETHERGUIDECALIBRATION('start');clock=clock+5;E:SelectGuide(g.id,last);clock=clock+5;SlashCmdList.AETHERGUIDECALIBRATION('stop');local s=AetherGuideCalibrationDB.sessions[1];assert(s.complete and #s.samples==3);assert(s.samples[1].guideId==g.id and s.samples[1].stepIndex==first);assert(s.samples[2].kind=='guide-step' and s.samples[2].stepIndex==last);assert(s.samples[3].kind=='stop');assert(not s.samples[1].character)
end)
test('all six crafting paths require actual four caps and skill targets through 300',function()
 local old=E.Adaptive.Skill;for _,name in ipairs({'alchemy','blacksmithing','enchanting','engineering','leatherworking','tailoring'})do local gg=assert(E:GetGuide('professions_crafting_'..name));assert(#gg.steps==10);for j,cap in ipairs({75,150,225,300})do local rank,target=gg.steps[j*2+1],gg.steps[j*2+2];assert(rank.skillCap==cap and target.skillTarget==cap);E.Adaptive.Skill=function()return cap-1,cap-1 end;assert(not E.Adaptive:Complete(rank,gg) and not E.Adaptive:Complete(target,gg));E.Adaptive.Skill=function()return cap,cap end;assert(E.Adaptive:Complete(rank,gg) and E.Adaptive:Complete(target,gg)) end end;E.Adaptive.Skill=old
end)
test('gathering loop candidates are complete permutations, not automatic reordering',function()
 local n=0;for id,v in pairs(E.GuideGatheringMetrics)do local gg=assert(E:GetGuide(id));assert(#v[4]==#gg.steps and v[4][1]==1 and v[3]>=50);local seen={};for _,i in ipairs(v[4])do assert(gg.steps[i] and not seen[i]);seen[i]=true end;assert(not O:EligibleGuide(gg));n=n+1 end;assert(n==3)
end)
test('endpoint corrections preserve experimental step IDs and warn on unchanged variants',function()
 local gg=assert(E:GetGuide('forever_alliance_60_draft_xp_terrain_v4'));local n=0;for _,s in ipairs(gg.steps)do if s.questId==96676 and s.action=='TURNIN' then assert(s.stepId=='q96676:turnin' and s.zoneMapId==2482 and s.x==43.9 and s.y==37.8 and s.gameWaypoint and not O:EndpointReview(s,gg));n=n+1 end end;assert(n==1)
 local row=O:EndpointReview({questId=96676,action='TURNIN',zoneMapId=1453,x=78.3,y=70.7},{faction='Alliance'});assert(row and row[1]==2482);assert(not O:EndpointReview({questId=96676,action='TURNIN',zoneMapId=1453,x=78.3,y=70.7},{faction='Horde'}))
end)
test('route panel shows all metrics without mutating steps',function()
 local id=E:StableStepIdentity(g.steps[first]);local rows=O:Rows(g,first);assert(#rows>=6 and E:StableStepIdentity(g.steps[first])==id)
end)
print('3.5 additional cases passed:',count)
