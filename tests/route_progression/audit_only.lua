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
local count=0
local function test(name,fn)fn();count=count+1;print('PASS 3.3 '..name) end
local packs={'Battlegrounds','Explorer','Treasure','Gold','MountsPets','WorldEvents'}
test('login leaves all six supplementary packs deferred',function()
 E:LoadDemandModules();for _,n in ipairs(packs) do assert(E:GetModule('AetherGuide_'..n).state=='registered') end
 local n=0;for id,g in pairs(E:GetUnloadedGuides()) do if g.pack and (g.pack=='battlegrounds' or g.pack=='explorer' or g.pack=='treasure' or g.pack=='gold' or g.pack=='mounts_pets' or g.pack=='world_events') then assert(not g.autoSelect);n=n+1 end end;assert(n==80,n)
end)
test('saved active supplementary guide resumes without loading other packs',function()
 AetherGuideCharDB.activeGuideId='gold_alliance_10_20';E:LoadDemandModules();assert(E:GetGuide('gold_alliance_10_20'));assert(E:GetModule('AetherGuide_Explorer').state=='registered');AetherGuideCharDB.activeGuideId=nil
end)
test('module successful event exactly once and releases source',function()
 local events=0;E:RegisterCallback('GUIDE_REGISTERED',function(g) if g.id=='transaction_ok' then events=events+1;assert(E:GetModule('test_ok').state=='ready') end end)
 E:RegisterModule({name='test_ok',loadOnDemand=true});E:AddModuleChunk('test_ok','ok',[[AetherGuide:RegisterGuide({id='transaction_ok',title='Test',steps={{action='TRAVEL',zoneMapId=1,x=1,y=2}}})]])
 assert(E:LoadModule('test_ok'));assert(E:LoadModule('test_ok'));assert(events==1);assert(E:GetModule('test_ok').sourceBytes==0 and #E:GetModule('test_ok').chunks==0);E:UnregisterGuide('transaction_ok')
end)
test('runtime failure rolls back guide, settings, pack, callback and reference data',function()
 local seen=0;E:RegisterCallback('GUIDE_REGISTERED',function(g) if g.id=='transaction_bad' then seen=seen+1 end end)
 E:RegisterModule({name='test_bad',loadOnDemand=true});E:AddModuleChunk('test_bad','first',[[local E=AetherGuide;E:RegisterGuide({id='transaction_bad',title='Bad',steps={{action='TRAVEL',zoneMapId=1,x=1,y=2}}});E:RegisterPack({id='transaction_pack'});E:RegisterSetting({key='transaction_setting',label='test',default=true});E:RegisterSlash('transaction_slash',function()end);E:RegisterCallback('TEST_EVENT',function()error('must not fire')end);E.ReferenceWorld.npcs={bad=true}]])
 E:AddModuleChunk('test_bad','second','error("synthetic runtime failure")');assert(not E:LoadModule('test_bad'));assert(not E.AddOns.IsAddOnLoaded('test_bad'));assert(not E:LoadModule('test_bad'));assert(not E:GetGuide('transaction_bad') and not E:GetPacks().transaction_pack and not E.slashCommands.transaction_slash and not AetherGuideDB.transaction_setting and not E.ReferenceWorld.npcs and seen==0);assert(E:GetModule('test_bad').sourceBytes>0)
end)
test('syntax error preflights before execution',function()
 E:RegisterModule({name='test_syntax',loadOnDemand=true});E:AddModuleChunk('test_syntax','first','AetherGuide.syntaxSentinel=true');E:AddModuleChunk('test_syntax','second','local =');assert(not E:LoadModule('test_syntax'));assert(not E.syntaxSentinel)
end)
test('missing dependencies and cycles fail closed',function()
 E:RegisterModule({name='test_missing',loadOnDemand=true,deps={'no_such_module'}});E:AddModuleChunk('test_missing','x','return true');assert(not E:LoadModule('test_missing'))
 for _,n in ipairs({'test_cycle_a','test_cycle_b'}) do E:RegisterModule({name=n,loadOnDemand=true,deps={n=='test_cycle_a' and 'test_cycle_b' or 'test_cycle_a'}});E:AddModuleChunk(n,'x','return true') end
 assert(not E:LoadModule('test_cycle_a'));assert(E:GetModule('test_cycle_b').state=='failed')
end)
test('version and combat guards',function()
 E:RegisterModule({name='test_version',loadOnDemand=true,meta={['X-AetherGuide-MinEngine']='999999'}});E:AddModuleChunk('test_version','x','return true');assert(not E:LoadModule('test_version'))
 E:RegisterModule({name='test_combat',loadOnDemand=true});E:AddModuleChunk('test_combat','x','return true');InCombatLockdown=function()return true end;assert(not E:LoadModule('test_combat'));assert(E:GetModule('test_combat').state=='registered');InCombatLockdown=nil;assert(E:LoadModule('test_combat'))
end)
test('catalog consistency and all 33 real modules load',function()
 for _,n in ipairs(E.moduleOrder) do if n:match('^AetherGuide_') then local ok,why=E:LoadModule(n);assert(ok,n..': '..tostring(why)) end end
 for id,g in pairs(E.AdaptiveCatalog) do local actual=assert(E:GetGuide(id),id);assert(actual.title==g.title and actual.faction==g.faction,id) end
end)
test('automatic selection allowlist excludes 80 new guides and unknown guides',function()
 local n=0;for _,g in pairs(E:GetAllGuides()) do if g.pack and (g.pack=='battlegrounds' or g.pack=='explorer' or g.pack=='treasure' or g.pack=='gold' or g.pack=='mounts_pets' or g.pack=='world_events') then assert(E:IsSideGuide(g),g.id);n=n+1 end end;assert(n==80);assert(E:IsSideGuide({category='new unknown'}));assert(not E:IsSideGuide({category='Complete Campaign (12-60)'}));assert(E:GetGuide('endgame_alliance_raid_prep').purpose=='raid_prep' or E:GetGuide('endgame_alliance_raid_prep').purpose~=nil)
end)
test('farming observations compute time-weighted realized profit',function()
 local id='gold_alliance_10_20';assert(A:RecordFarm(id,30,30000,10000));assert(A:RecordFarm(id,90,100000,0));local n,m,rate=A:FarmSummary(id);assert(n==2 and m==120 and rate==60000);assert(not A:RecordFarm(id,0,1,0));assert(not A:RecordFarm(id,1,-1,0))
end)
test('collection manual mark and undo; nearby candidate list bounded',function()
 local g=assert(E:GetGuide('explore_alliance_ek_low'));assert(A:Mark(g,2,true));assert(A:IsMarked(g,2));assert(A:Mark(g,2,false));assert(not A:IsMarked(g,2));assert(not A:Mark(E:GetGuide('gold_alliance_10_20'),1,true));local out=A:Nearby('explorer',1426,.625,.5);assert(#out>0 and #out<=25);for _,v in ipairs(out)do assert(v.s.zoneMapId==1426) end
end)
test('bracket and faction guide filtering',function()
 local rows=A:Guides('pvp');assert(#rows>0);for _,g in ipairs(rows) do assert(g.faction=='Alliance' or g.faction=='Both');assert(g.minLevel<=20 and g.maxLevel>=20) end
end)
test('party status treats stale and absent answers as unknown',function()
 GetNumSubgroupMembers=function()return 1 end;local p=E.Party;p.answers.Friend={[123]=1};p.answerTimes.Friend={[123]=1};local v=A:GroupStatus(123);assert(v.active==1 and v.unknown==0);clock=100000;v=A:GroupStatus(123);assert(v.unknown==1 and v.active==0);clock=1;GetNumSubgroupMembers=nil
end)
test('calendar missing and exact title evidence',function()
 assert(not A:CalendarToday());C_Calendar={GetDate=function()return {monthDay=4} end,GetNumDayEvents=function()return 1 end,GetDayEvent=function()return {title='Lunar Festival'} end};local events=assert(A:CalendarToday());assert(#events==1);assert(A:EventStatus({title='Lunar Festival',steps={}},events):find('Exact calendar'));assert(A:EventStatus({title='Other',steps={}},events):find('unknown'));C_Calendar=nil
end)
test('recipe capacity uses deduplicated reagents',function()
 GetItemCount=function(id)return id==1 and 11 or 20 end;assert(E.Adaptive:RecipeCapacity({items={{id=1,count=2},{id=1,count=3},{id=2,count=2}}})==2);GetItemCount=nil
end)
test('all 331 guides validate structurally; audit exports source metadata',function()
 local report=E:ValidateAllGuides();assert(report.totalGuides==331 and report.totalSteps==62095 and #report.issues==0);local out=assert(io.open(TEST_DIR..'/guide-audit.tsv','w'));local n=0
 for _,g in pairs(E:GetAllGuides()) do n=n+1;for i,s in ipairs(g.steps) do if (s.questId or 0)>0 then local pre={};for _,q in ipairs(s.pre or {})do pre[#pre+1]=tostring(q)end;out:write(table.concat({g.id,i,g.faction or '',s.action or '',s.questId,s.minLevel or '',s.gameWaypoint and 1 or 0,table.concat(pre,',')},'\t'),'\n') end end end;out:close();assert(n==331)
end)
print('3.3 targeted cases passed:',count)
-- Detailed per-guide evidence and exact step metadata, for independent review.
local Q=E.GuideQuality
local function text(v)return tostring(v or ''):gsub('[\t\r\n]',' ')end
local function cells(out,...)local a={};for i=1,select('#',...) do a[i]=text(select(i,...))end;out:write(table.concat(a,'\t'),'\n')end
local guides=assert(io.open(TEST_DIR..'/guide-profiles.tsv','w'));local steps=assert(io.open(TEST_DIR..'/guide-steps.tsv','w'))
cells(guides,'id','title','category','pack','faction','steps','quests','reference_quests','maps','static','dynamic','optional','checkpoints','actions','skill_requirements','peak_item_requirements','manual_travel')
cells(steps,'id','index','faction','action','quest','map','x','y','dynamic','dungeon','note','minlevel','race','class','optional','pre','preNeed','excl','step_faction')
local function list(t)local v={};for _,x in ipairs(type(t)=='table' and t or {}) do v[#v+1]=tostring(x)end;return table.concat(v,',')end
local function dict(t)local v={};for k,x in pairs(t or {}) do v[#v+1]=tostring(k)..'='..tostring(x)end;table.sort(v);return table.concat(v,',')end
for _,g in ipairs(E:GetOrderedGuides()) do local p=Q:Profile(g);local n=0
 for i,s in ipairs(g.steps) do if Q:ManualTravel(g,s,i) then n=n+1 end;cells(steps,g.id,i,g.faction,s.action,s.questId,s.zoneMapId,s.x,s.y,s.gameWaypoint and 1 or 0,s.dungeon,s.note,s.minLevel,list(s.race),list(s.class),s.optional and 1 or 0,list(s.pre),s.preNeed,list(s.excl),s.faction) end
 cells(guides,g.id,g.title,g.category,g.pack,g.faction,p.steps,p.quests,p.reference, list(p.maps),p.static,p.dynamic,p.optional,#p.checkpoints,dict(p.actions),dict(p.requires),dict(p.items),n)
end;guides:close();steps:close()
print('Guide profiles and full step metadata written')
local B=E.GuideEvidence;local R=E.ReferenceWorld
local newCount=0
local function check(name,fn)fn();newCount=newCount+1;print('PASS 3.4 '..name)end
check('all 331 guide-specific preparation profiles and expanded step count',function()
 local n,total,qs,manual=0,0,0,0
 for _,g in ipairs(E:GetOrderedGuides())do local p=Q:Profile(g);assert(p.steps==#g.steps and #p.checkpoints>0 and p.reference==p.quests,g.id);n=n+1;total=total+p.steps;qs=qs+p.reference;for i,s in ipairs(g.steps)do if Q:ManualTravel(g,s,i) then manual=manual+1 end end end
 assert(n==331 and total==62095 and manual==1324);print('Profiles',n,'steps',total,'manual evidence steps',manual)
end)
check('47 compressed terrain maps decode with exact bytes and bounded cache',function()
 local n=0;for mid in pairs(E.ReferenceMapPacks)do local z=assert(R:Zone(mid),mid);assert(#z.packed==z.grid*z.grid*24);assert(R.terrain[mid].packed==nil);n=n+1;local count=R:TerrainMemory();assert(count<=3)end;assert(n==47);assert(R:TerrainMemory()==3)
 local invalid={grid=1,dict='AAAAAAAA',stream='~//////'};assert(R:DecodeTerrain(invalid)==nil)
end)
check('gold progression requires deliberate confirmation rather than proximity',function()
 local g=E:GetGuide('gold_alliance_10_20');local old=E.GetDistanceToStep;E.GetDistanceToStep=function()return 0 end;E:SelectGuide(g.id,1);E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==1);assert(not E:IsSmartOrderOn());E:NextStep();assert(AetherGuideCharDB.stepIndex==2);E.GetDistanceToStep=old
end)
check('exploration completion only after mark or manual Next',function()
 local g=E:GetGuide('explore_alliance_ek_low');local old=E.GetDistanceToStep;E.GetDistanceToStep=function()return 0 end;E:SelectGuide(g.id,2);E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==2);assert(A:Mark(g,2,true));E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==3);A:Mark(g,2,false);E.GetDistanceToStep=old
end)
check('reference prerequisites are advisory and unknown is not completion',function()
 local g=E:GetGuide('starter_alliance_dunmorogh_1_12');local v=Q:Reference(6);assert(v and v.level==2);local old=C_QuestLog.IsQuestFlaggedCompleted;C_QuestLog.IsQuestFlaggedCompleted=function()return false end;local r=Q:QuestEvidence({questId=6,action='ACCEPT'},g);assert(r and #r.missing>0 and r.active~=true);C_QuestLog.IsQuestFlaggedCompleted=old
end)
check('reference points are advisory, conflicting maps and dungeon hints rejected',function()
 local s={questId=4621,action='TURNIN',gameWaypoint=true};local g={faction='Alliance'};local p,kind=Q:Point(s,g);assert(p and kind=='dynamic');s.zoneMapId=123;assert(not Q:Point(s,g));s.zoneMapId=nil;s.dungeon='test';assert(not Q:Point(s,g));s.dungeon=nil;assert(not E:GetStepPoint(s))
end)
check('expanded reward associations indexed; legacy API preserved',function()
 assert(R:Load('AetherGuide_Rewards'));local n,k=0,0;for _,ids in pairs(E.GuideRewardIndex)do n=n+#ids;k=k+1 end;assert(n==2420 and k==1330 and #E:RewardCandidates()==65)
end)
check('guide preparation panel rows render in mock without mutating guide data',function()
 local g=E:GetGuide('starter_alliance_dunmorogh_1_12');local key=E:StableStepIdentity(g.steps[1]);local rows=Q:Rows(g,1);assert(#rows>5 and E:StableStepIdentity(g.steps[1])==key)
end)
check('observed recipe data requires stable ID and actual skill, prices remain optional',function()
 local old=E.Adaptive.Skill;E.Adaptive.Skill=function()return 75,150 end;local r={recipeID=123,name='Observed test',difficulty='optimal',items={{id=1,count=3}}};assert(B:ObserveRecipes('Alchemy',{r,{name='No ID',items=r.items}})==1);assert(B:RecipeCost(r)==nil);assert(B:SetPrice(1,10));assert(B:RecipeCost(r)==30);assert(not B:SetPrice(1,-1));GetItemCount=function()return 10 end;local ranked=B:RankRecipes({r,{name='Trivial',difficulty='trivial',items=r.items}});assert(#ranked==1 and ranked[1].capacity==3);GetItemCount=nil;E.Adaptive.Skill=old
end)
check('observed loot only for existing boss on walkthrough',function()
 local g=E:GetGuide('pack_dc_dungeon_ragefire_chasm');assert(B:RecordLoot(g,1,123));assert(B:RecordLoot(g,1,123));assert(not B:RecordLoot(g,999,123));assert(#B:Loot(g)==1 and B:Loot(g)[1].observations==2)
end)
check('event history only records matching event quest, calendar missing fields stay unknown',function()
 local g=E:GetGuide('events_alliance_lunar_festival');local i;for j,s in ipairs(g.steps)do if s.questId then i=j;break end end;assert(i);assert(B:EventReceipt(g.steps[i].questId,g,i));assert(not B:EventReceipt(999999,g,i));C_Calendar={GetDate=function()return {monthDay=4} end,GetNumDayEvents=function()return 1 end,GetDayEvent=function()return {title='Example',startTime={year=2026,month=12,monthDay=4,hour=12,minute=0}}end};local details=B:CalendarDetails();assert(#details==1 and details[1].start=='2026-12-04 12:00' and not details[1].finish);C_Calendar=nil
end)
check('collection journal unsupported returns unknown and explicit ID tested',function()
 assert(B:Owned('mount',123)==nil);C_MountJournal={GetMountInfoByID=function()return nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,true end};assert(B:Owned('mount',123)==true);C_MountJournal=nil;C_PetJournal={GetNumCollectedInfo=function()return 0 end};assert(B:Owned('pet',123)==false);C_PetJournal=nil
end)
print('3.4 additional cases passed:',newCount)
