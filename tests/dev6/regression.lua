local function noop() end
local clock=1
function GetTime() return clock end
function UnitClass() return "Warrior","WARRIOR" end
function UnitRace() return "Human","Human" end
function UnitFactionGroup() return "Alliance" end
function UnitLevel() return 20 end
function UnitName() return "Tester" end
function CreateFrame() return setmetatable({}, {__index=function() return noop end}) end
function geterrorhandler() return function(e) error(e) end end
local done,onquest={},{}
C_QuestLog={IsQuestFlaggedCompleted=function(q) return done[q] end,IsOnQuest=function(q) return onquest[q] end}
AetherGuideDB={smartOrder=false,autoWaypoint=false}; AetherGuideCharDB={guideProgress={},skippedSteps={}}
local function loadAddon(name,file) assert(loadfile(ROOT.."/"..name.."/"..file))(name,{}) end
local function core(f) loadAddon("AetherGuide",f) end
for _,f in ipairs({"Registry.lua","Core.lua","CampaignLoader.lua","GuideCatalog.lua","AdaptiveCatalog.lua","Development.lua","Icons.lua", "Theme.lua","Importer.lua","RouteCodec.lua","Branches.lua","Comms.lua"}) do core(f) end
local E=AetherGuide
E.ShowRouteNotice=noop
local function loadToc(name)
 for line in io.lines(ROOT.."/"..name.."/"..name..".toc") do
  line=line:gsub("\r$","")
  if line:match("%.lua$") then loadAddon(name,line) end
 end
end
loadToc("AetherGuide_Starter"); loadToc("AetherGuide_Campaign")
assert(not E:IsCampaignFamilyLoaded("speed"))
local loadCalls,loaded={}, {AetherGuide_Campaign=true}
C_AddOns={IsAddOnLoaded=function(n) return loaded[n] end,LoadAddOn=function(n)
    loadCalls[#loadCalls+1]=n; loadToc(n); loaded[n]=true; return true
end}
assert(E:LoadCampaignFamily("speed")); assert(E:IsCampaignFamilyLoaded("speed") and not E:IsCampaignFamilyLoaded("dungeon"))
assert(E:EnsureGuideLoaded(E.CampaignCatalog.families.dungeon[1])); assert(E:IsCampaignFamilyLoaded("dungeon"))
assert(#loadCalls==2); assert(E:LoadCampaign()); assert(#loadCalls==5)
print("PASS independent route family loading and lazy guide lookup")
local r=E:ValidateAllGuides(); print("Built-in route validation:",r.totalGuides,r.totalSteps,#r.issues); assert(#r.issues==0)

local originalGuideIDs={};for id in pairs(E:GetAllGuides()) do originalGuideIDs[id]=true end
local failures=0
local fields={}
for _,g in pairs(E:GetAllGuides()) do
 for _,s in ipairs(g.steps) do for k,v in pairs(s) do fields[k]=fields[k] or {}; fields[k][type(v)]=true end end
 local encoded,err=E:ExportGuideToString(g)
 if not encoded then print("ENCODE FAILURE",g.id,err); failures=failures+1 else
  local decoded,why=E:ParseGuideString(encoded); assert(decoded,why); assert(E:ExportGuideToString(decoded)==encoded,g.id)
 end
end
assert(failures==0,failures.." route export failures")
print("All guide AG2 round trips passed")
local count=0
local function test(name,fn) fn(); count=count+1; print("PASS "..name) end
local function step(action,x,choice) return {action=action,zoneMapId=1,x=x or 20,y=25,choice=choice} end
local g={id="dev_test",title="Test",choices={{group="path",options={{id="a"},{id="b"}}}},steps={step("TRAVEL",20,"b"),step("TRAVEL",20,"a"),step("TRAVEL",30,"a"),step("TRAVEL",40)}}
E:RegisterGuide(g)
test("branch switching restores independent progress",function()
 E:SelectGuide(g.id,3); E.Branches:SetChoice(g,"path","b"); assert(AetherGuideCharDB.stepIndex==1); E.Branches:SetChoice(g,"path","a"); assert(AetherGuideCharDB.stepIndex==3)
end)
test("applicable progress",function() local done,total=E:GetApplicableProgress(g); assert(done==1 and total==3); assert(E:GetGuideProgressPercent(g)==33) end)
test("completed sentinel",function() E:SelectGuide(g.id,5); assert(AetherGuideCharDB.stepIndex==5 and E:GetActiveStep()==nil) end)
test("coordinate units",function() local _,x,y=E:GetStepPoint({zoneMapId=1,x=.5,y=40}); assert(x==.005 and y==.4); local _,a,b=E:GetStepPoint({zoneMapId=1,x=.5,y=.4,coordUnit="normalized"}); assert(a==.5 and b==.4) end)
test("AG2 nested fields and escaped content",function() local s=step("GRIND"); s.level=30; s.note="line\n;~%| last "; s.vendor={food=true}; local a={id="test",title="title",steps={s}}; local txt=assert(E:ExportGuideToString(a)); local b=assert(E:ParseGuideString(txt)); assert(b.steps[1].level==30 and b.steps[1].note==s.note and b.steps[1].vendor.food); assert(not E:ParseGuideString(txt.."x")); assert(not E:ParseGuideString("AG2:00000000:m0:")) end)
test("legacy AG1 and bad route rejection",function() assert(E:ParseGuideString("AG1:test~Title~General~Both~1~60~;TRAVEL,0,1,20,20,note")); assert(not E:ParseGuideString("AG1:test~Title~General~Both~1~60~;BOGUS,0,1,200,20,note")); assert(not E:ParseGuideString("AG1:test~Title~General~Both~1~60~;TRAVEL,0,1,-1,20,note")) end)
test("dungeon category",function() assert(E:IsSideGuide({category="Dungeon quests"})) end)
test("accept availability",function() local s=step("ACCEPT"); s.questId=900000; s.minLevel=30; local a={id="accept_test",title="Accept test",steps={s}}; E:RegisterGuide(a); E:SelectGuide(a.id,1); assert(not E:WantsToAccept(s.questId)); s.minLevel=10; assert(E:WantsToAccept(s.questId)) end)
test("large transfer beyond 120 seconds",function() local c=E.Comms; local output; for n=1,200 do clock=n; output=c:Collect("Tester2",("abc^%d^200^x"):format(n)); if n<200 then assert(output==nil) end end; assert(output==string.rep("x",200)); assert(not c:Collect("Tester2","bad^0^1^oops")) end)
test("transfer duplicate conflict",function() local c=E.Comms; assert(not c:Collect("Tester2","a^1^2^x")); assert(not c:Collect("Tester2","a^1^2^y")); assert(not c:Collect("Tester2","a^2^2^z")) end)
test("registry quest index invalidation",function() assert(#E:GetQuestRouteEntries(900000)==1); E:UnregisterGuide("accept_test"); assert(#E:GetQuestRouteEntries(900000)==0) end)
test("Hardcore profile",function() local h={id="hc_test",title="Hardcore",category="Hardcore-safe route (12-60)",steps={step("TRAVEL")}}; E:RegisterGuide(h); E:SelectGuide(h.id,1); AetherGuideDB.smartOrder=true; assert(not E:IsSmartOrderOn()); AetherGuideDB.hardcoreConservative=false; assert(E:IsSmartOrderOn()) end)
test("Campaign manifest coverage",function() local p=E:GetPacks().campaign; assert(p and #p.guides==104 and #p.families.dungeon==34) end)
test("save migration",function() local old=AetherGuideCharDB; AetherGuideCharDB={stepIndex="3",guideProgress={x="2"}}; E:MigrateDevelopmentState(); assert(AetherGuideCharDB.stepIndex==3 and AetherGuideCharDB.guideProgress.x==2 and type(AetherGuideCharDB.choiceProgress)=="table"); AetherGuideCharDB=old end)
test("deferred pack resume",function() local db=AetherGuideCharDB; local old=db.activeGuideId; db.activeGuideId="not_loaded"; assert(E:NeedsCampaignForResume()); db.activeGuideId=g.id; assert(not E:NeedsCampaignForResume()); db.activeGuideId=old end)
test("stable layout insertion and unique skip remap",function()
 local route={id="layout_test",title="Layout",steps={step("TRAVEL",11),step("TRAVEL",22),step("TRAVEL",33)}}
 E:RegisterGuide(route); E:SelectGuide(route.id,3)
 AetherGuideCharDB.skippedSteps[route.id]={[2]=true}; AetherGuideCharDB.pathProgress=AetherGuideCharDB.pathProgress or {}; AetherGuideCharDB.pathProgress[route.id]={a={step=3}}
 table.insert(route.steps,2,step("TRAVEL",44)); E:ReconcileRouteLayout(route)
 assert(AetherGuideCharDB.stepIndex==4 and AetherGuideCharDB.guideProgress[route.id]==4)
 assert(AetherGuideCharDB.skippedSteps[route.id][3] and not AetherGuideCharDB.skippedSteps[route.id][2]); assert(AetherGuideCharDB.pathProgress[route.id].a.step==4)
end)
test("explicit stable ID and content fingerprints",function()
 local a,b=step("TRAVEL",11),step("TRAVEL",22); assert(E:StableStepIdentity(a)~=E:StableStepIdentity(b)); a.stepId="one"; b.stepId="one"; assert(E:StableStepIdentity(a)==E:StableStepIdentity(b))
end)
test("navigation scheduler frequency and visibility",function()
 local n,visible=0,true; E:RegisterNavigationTask("test",0.1,function() return visible end,function() n=n+1 end)
 E:RunNavigationTasks(0.04); assert(n==0); E:RunNavigationTasks(0.07); assert(n==1); visible=false; E:RunNavigationTasks(10); assert(n==1); visible=true; E:RunNavigationTasks(1); assert(n==2)
end)
test("Hardcore risk confirmation and stale callback",function()
 AetherGuideDB.hardcoreConservative=true
 local hc=E:GetGuide("hc_test"); E:SelectGuide(hc.id,1)
 local notice; E.ShowRouteNotice=function(_,v) notice=v end; local n=0
 E:ConfirmHardcoreAdvance(function() n=n+1 end); assert(n==0 and notice.id=="hardcoreConfirm"); notice.buttons[1].fn(); assert(n==1)
 E:SelectGuide(g.id,2); notice.buttons[1].fn(); assert(n==1)
end)
test("Fantasy Glass optional API registration and theme sync",function()
 core("FantasyGlass.lua"); assert(not E:IsFantasyGlassLinked()); E.FantasyGlassBeforePosition()
 local registered,theme=0,nil; E.SyncExternalGlassTheme=function(_,v) theme=v end
 FantasyGlassUI_API={version=1,GetColor=function() return .2,.3,.4 end,RegisterInfoPiece=function() registered=registered+1 end,RegisterCommand=function() registered=registered+1 end,RegisterToolWindow=function() registered=registered+1 end,RegisterGuideTopic=function() registered=registered+1 end,OnThemeChanged=function() registered=registered+1 end}
 E.FantasyGlassBeforePosition(); E.FantasyGlassBeforePosition(); assert(registered==5 and theme.borderColor[2]==.3); FantasyGlassUI_API=nil
end)
test("Gear comparison with simulated item APIs",function()
 core("Gear.lua"); E.ScoreItemForClass=function(_,link) return link=="new" and 20 or 10 end
 GetInventoryItemLink=function(_,slot) if slot==1 then return "old" end end
 C_Item={IsEquippableItem=function() return true end,GetItemInfoInstant=function() return 1,nil,nil,"INVTYPE_HEAD" end,GetItemInfo=function() return nil,nil,nil,nil,10 end}
 local cmp=E.Gear:Compare("new"); assert(cmp and cmp.slot==1 and cmp.wearable and cmp.gain==1)
end)

test("core method identities survive feature loading",function()
 local names={"GetActiveStep","SelectGuide","SkipStep","UnskipStep","EvaluateProgress","BuildBugReport"}; local before={}; for _,n in ipairs(names) do before[n]=E[n] end
 E.HideRouteNotice=noop; core("SkipChain.lua"); core("Repeatable.lua"); core("BugButton.lua")
 for _,n in ipairs(names) do assert(before[n]==E[n],n) end
 core("Rewards.lua"); local pick=E.PickBestReward; core("RewardRules.lua"); assert(pick==E.PickBestReward)
 core("MapPins.lua"); local refresh=E.RefreshWorldMapPins; core("Accessibility.lua"); assert(refresh==E.RefreshWorldMapPins)
end)
test("skip cascade and undo explicit hooks",function()
 AetherGuideDB.smartOrder=false; AetherGuideDB.hardcoreConservative=true
 local a=step("ACCEPT");a.questId=810001;local b=step("TURNIN");b.questId=a.questId;local c=step("ACCEPT");c.questId=810002;c.pre={a.questId}; local d=step("TURNIN");d.questId=c.questId
 local route={id="skip_hooks",title="Skip hooks",steps={a,b,c,d,step("TRAVEL",99)}};E:RegisterGuide(route);E:SelectGuide(route.id,1);E:SkipStep()
 assert(E:IsStepSkipped(route.id,1) and E:IsStepSkipped(route.id,2) and E:IsStepSkipped(route.id,3) and E:IsStepSkipped(route.id,4));assert(E:UnskipStep(route.id,1));for i=1,4 do assert(not E:IsStepSkipped(route.id,i)) end
end)
test("virtual level stop dismissal preserves active quest",function()
 local a=step("ACCEPT");a.questId=810003;a.minLevel=30;local route={id="virtual_hooks",title="Virtual hooks",steps={a,step("GRIND")}};E:RegisterGuide(route);E:SelectGuide(route.id,1);local v=E:GetActiveStep();assert(v and v.virtual);E:SkipStep();assert(E:GetActiveStep()==a and not E:IsStepSkipped(route.id,1))
end)
test("repeatable selection resets finished lap",function()
 local route={id="repeat_hooks",title="Repeat hooks",repeatable=true,steps={step("TRAVEL",99)}};E:RegisterGuide(route);E:SelectGuide(route.id,2);assert(E.Repeatable:IsFinished(route));assert(E:SelectGuide(route.id));assert(E.Repeatable:Lap(route.id)==2 and AetherGuideCharDB.stepIndex==1)
end)
test("reward rules extension is called without overriding picker",function()
 GetQuestItemLink=function()return "item" end; local original=E.RewardRules.Pick;E.RewardRules.Pick=function()return 2 end;assert(E:PickBestReward(2)==2);E.RewardRules.Pick=original
end)
test("shared semantic color and tint",function()
 assert(E:ColorText("ACCEPT","x")=="|cff66ff99x|r");local args;local object={SetColorTexture=function(_,...)args={...}end};E:Tint(object,"SetColorTexture","ACCEPT",.8);assert(args[1]==.4 and args[2]==1 and args[4]==.8)
end)
core("Travel.lua");core("HardcoreTravel.lua");core("QuestVerification.lua")
local H=E.HardcoreTravel;local function pos(x,y,c)return {cont=c or 1,x=x,y=y or 0}end
local function graph() return {nodes={a=pos(0),b=pos(100),c=pos(200),d=pos(0,100),e=pos(200,100)},edges={{a="a",b="b",kind="walk",both=true},{a="b",b="c",kind="walk",both=true},{a="a",b="d",kind="walk",both=true},{a="d",b="e",kind="walk",both=true},{a="e",b="c",kind="walk",both=true}},hazards={}} end
test("Hardcore reviewed graph rejoin midsegment and directional edge",function()
 local d=graph();local plan=assert(H:Plan(pos(50),pos(200),d));assert(#plan.legs>=1);assert(not H:Plan(pos(50,30),pos(200),d));local one={nodes={a=pos(0),b=pos(100)},edges={{a="a",b="b",kind="walk"}},hazards={}};assert(H:Plan(pos(40),pos(80),one));assert(not H:Plan(pos(80),pos(40),one))
end)
test("Hardcore hazard avoidance and alternate path",function()
 local d=graph();d.hazards.h={cont=1,x=100,y=0,radius=25};local plan=assert(H:Plan(pos(0),pos(200),d));local found=false;for _,l in ipairs(plan.legs)do if l.toName=="d" then found=true end;assert(H:ClearSegment(l.from,l.to,d.hazards)) end;assert(found);d.hazards.start={cont=1,x=0,y=0,radius=10};assert(not H:Plan(pos(0),pos(200),d))
end)
test("Hardcore caution opt-in and directed ship travel",function()
 local d={nodes={a=pos(0),b=pos(100,0,2)},edges={{a="a",b="b",kind="ship",risk=1}},hazards={}};assert(not H:Plan(pos(0),pos(100,0,2),d));assert(H:Plan(pos(0),pos(100,0,2),d,{allowCaution=true}));assert(not H:Plan(pos(100,0,2),pos(0),d,{allowCaution=true}))
end)
test("Hardcore fail closed for no route, low health and combat",function()
 E:SelectGuide("hc_test",1);assert(H:Hint(E:GetActiveStep(),E:GetActiveGuide(),pos(0),pos(100)).blocked)
 UnitHealth=function()return 1 end;UnitHealthMax=function()return 100 end;assert(H:Hint(E:GetActiveStep(),E:GetActiveGuide(),pos(0),pos(2)).blocked);UnitHealth=nil;UnitHealthMax=nil
 UnitAffectingCombat=function()return true end;assert(H:Hint(E:GetActiveStep(),E:GetActiveGuide(),pos(0),pos(2)).blocked);UnitAffectingCombat=nil
 assert(H:Hint(E:GetActiveStep(),E:GetActiveGuide(),pos(0),pos(10)).target)
end)
test("live waypoint observations distinguish absent server point",function()
 local a=step("ACCEPT");a.questId=810004;a.gameWaypoint=true;local route={id="observe",title="Observe",steps={a}};E:RegisterGuide(route);E:SelectGuide(route.id,1)
 C_QuestLog.GetNextWaypoint=function()return 1436,.4,.5 end;local v=assert(E.QuestVerification:CaptureActive());assert(v.mapId==1436 and v.x==.4 and E.QuestVerification:Export():find("1436"));C_QuestLog.GetNextWaypoint=function()return nil end;v=assert(E.QuestVerification:CaptureActive());assert(not v.mapId);C_QuestLog.GetNextWaypoint=nil
end)
print("Regression cases passed:",count+1)
-- DEV5 native integration: same simulated client environment, actual generated data.
core("ReferenceManifest.lua");core("ReferenceWorld.lua");core("TerrainNavigation.lua")
local R,N=E.ReferenceWorld,E.TerrainNavigation
local added=0
local function v5(name,fn)fn();added=added+1;print("PASS DEV5 "..name)end
v5("lazy world data before explicit use",function()assert(next(R.terrain)==nil and not R.npcs and not R.services and not R.risks and not R.transport)end)
v5("all 47 packed maps register and contain expected graph",function()
 local maps,nodes,edges=0,0,0
 for mid in pairs(E.ReferenceMapPacks) do local z=assert(R:Zone(mid));maps=maps+1;assert(z.grid==96);for c=0,z.grid*z.grid-1 do for r=1,3 do local id=c*4+r;local mask,conn=N:Node(z,id);if mask then nodes=nodes+1;for d=0,7 do if math.floor(conn/4^d)%4>0 then edges=edges+1 end end end end end end
 assert(maps==47 and nodes==463980 and edges==2377612, maps.."/"..nodes.."/"..edges);local g,c=0,0;for _,d in pairs(R.gates) do for _,list in pairs(d)do g=g+1;c=c+#list end end;assert(g==143 and c==4853)
end)
v5("real Westfall terrain connected path and coroutine",function()
 local z=assert(R:Zone(1436));local a,b=N:Locate(z,.56,.312),N:Locate(z,.563,.475);assert(a and b);local p=assert(N:Search(z,a,b));assert(#p.ids>1 and p.yards>0 and p.reviewed==false)
 local co=coroutine.create(function()return N:Search(z,a,b,true)end);local result;repeat local ok,v=coroutine.resume(co);assert(ok,v);result=v until coroutine.status(co)=="dead";assert(result.yards==p.yards)
end)
v5("reference wet and ambiguous endpoints rejected",function()
 local z={grid=1,rect={0,0,100,100},packed="P//AAA1A".."AAAAAAAA".."AAAAAAAA"};assert(not N:Locate(z,.1,.1));z.packed="P//AAA0A".."P//AAA0A".."AAAAAAAA";assert(not N:Locate(z,.1,.1));assert(not N:Locate(z,-1,0))
end)
v5("service risk NPC and transport database integrity",function()
 local svc=assert(R:Data("services"));local n=0;for _,ss in pairs(svc)do n=n+#ss end;assert(n==1528);local r=assert(R:Data("risks"));n=0;for _ in pairs(r)do n=n+1 end;assert(n==2317);local e=assert(R:Data("npcs"));n=0;for _ in pairs(e)do n=n+1 end;assert(n==10119 and e[234].elite);assert(#R:Services(1436,"vendor","Alliance")>0);local t=assert(R:Data("transport"));assert(#t.flightNodes==69 and #t.flightPaths==290 and #t.transportLegs==25)
end)
v5("transport requires unlocked and faction compatible nodes and ship review",function()
 GetMoney=function()return 100000 end
 local ctx=assert(R:TransportContext({taxi={{id=2,cont=0,x=-8832.8,y=478.6},{id=4,cont=0,x=-10628.9,y=1036.7},{id=23,cont=1,x=1677.6,y=-4315.7}},speed=7}));assert(#ctx.taxi==2 and ctx.flightEdges[2][4] and ctx.flightEdges[4][2] and #ctx.ships==0)
 AetherGuideCharDB.referenceTransport={[1]={seconds=123,faction="Alliance"}};ctx=R:TransportContext({taxi={}});assert(#ctx.ships==1 and ctx.ships[1].directed and ctx.ships[1].seconds==123);AetherGuideCharDB.referenceTransport=nil
end)
v5("experimental opt-in selection and side-guide exclusion",function()
 local id="forever_alliance_60_draft_xp_terrain_v4";assert(not E:EnsureGuideLoaded(id));assert(not E:SelectGuide(id));E:SetSetting("experimentalRoutes",true);assert(E:EnsureGuideLoaded(id));for k in pairs(E.ExperimentalGuideIDs)do local g=assert(E:GetGuide(k));assert(g.experimental and E:IsSideGuide(g));local encoded=assert(E:ExportGuideToString(g));local parsed=assert(E:ParseGuideString(encoded));assert(parsed.experimental and E:ExportGuideToString(parsed)==encoded) end
 assert(E:SelectGuide(id,1));assert(not E:IsSmartOrderOn());E:SetSetting("experimentalRoutes",false);assert(not E:SelectGuide(id));assert(not E:GetActiveGuide())
end)
v5("Hardcore never uses reference graph",function()
 assert(E:SelectGuide("hc_test",1));local hint=H:Hint(E:GetActiveStep(),E:GetActiveGuide(),pos(0),pos(200));assert(hint.blocked);assert(not hint.referenceMap)
end)
print("DEV5 regression cases passed:",added)
v5("NPC reference spawn query and rank",function()local n=assert(R:NPC(523));assert(n.rank==1 and n.minLevel==55 and n.name=="Thor");local ss=R:NPCSpawns(523,1436);assert(#ss>0 and math.abs(ss[1].x-56.55)<.01)end)
v5("native hint, background search, and map segment integration",function()
 E:SelectGuide("dev_test",1);E:SetSetting("referenceNavigation",true);E:SetSetting("hardcoreConservative",true)
 C_Map={GetBestMapForUnit=function()return 1436 end,GetPlayerMapPosition=function()return {x=.56,y=.312}end,GetWorldPosFromMapPos=function(_,v)return 0,{x=v.x*1000,y=v.y*1000} end}
 local s={action="TRAVEL",zoneMapId=1436,x=56.3,y=47.5};E:ResetTravelHint();local h=E:GetTravelHint(s);assert((h==nil or not h.blocked) and N.job)
 local ticks=0;while N.job do N:Tick();ticks=ticks+1;assert(ticks<160) end;h=assert(E:GetTravelHint(s));assert(h.kind=="referenceWalk" and h.referenceMap==1436 and h.target and #h.referencePoints>1)
 core("RouteAhead.lua");core("RouteLines.lua");local old=E.GetTravelHint;E.GetTravelHint=function()return h end;local segs=E.RouteLines:MapSegments(1436);assert(#segs>0 and #segs<=64);assert(#E.RouteLines:MapSegments(1429)==0);E.GetTravelHint=old;C_Map=nil
end)
print("DEV5 total regression cases passed:",added)

v5("final 116 registered guide structural validation",function()
 local remove={};for id in pairs(E:GetAllGuides())do if not originalGuideIDs[id] and not E.ExperimentalGuideIDs[id] then remove[#remove+1]=id end end;for _,id in ipairs(remove)do E:UnregisterGuide(id) end
 local report=E:ValidateAllGuides();print("DEV5 complete validation:",report.totalGuides,report.totalSteps,#report.issues);assert(report.totalGuides==116 and #report.issues==0)
end)
print("DEV5 total regression cases passed:",added)

-- DEV6 additions
core("EndgameProgress.lua")
local G=E.Endgame
local n6=0
local function v6(name,fn) fn();n6=n6+1;print("PASS DEV6 "..name) end
v6("Endgame lazy catalog and selection",function()
 assert(not E:GetGuide("endgame_alliance_raid_prep"));assert(E.GuideCatalog.endgame_alliance_raid_prep.unloaded)
 assert(E:EnsureGuideLoaded("endgame_alliance_raid_prep"));assert(E:GetPacks().endgame)
 local count=0;for id,g in pairs(E:GetAllGuides()) do if g.pack=="endgame" then count=count+1;assert(E:IsSideGuide(g));assert(g.kind=="endgame" and g.autoSelect==false);local x=assert(E:ExportGuideToString(g));assert(E:ExportGuideToString(assert(E:ParseGuideString(x)))==x) end end;assert(count==20)
end)
v6("manual tasks cannot complete by proximity or smart order",function()
 local g=E:GetGuide("endgame_alliance_raid_prep");local idx;for i,s in ipairs(g.steps) do if s.action=="ENCHANT" then idx=i;break end end;assert(idx);assert(E:SelectGuide(g.id,idx));local old=E.GetDistanceToStep;E.GetDistanceToStep=function()return 0 end;E:EvaluateProgress();assert(AetherGuideCharDB.stepIndex==idx);assert(not E:IsSmartOrderOn());E.GetDistanceToStep=old
end)
v6("reputation target and live remaining calculation",function()
 C_Reputation={GetFactionDataByID=function(id) if id==529 then return {reaction=5,currentReactionThreshold=3000,nextReactionThreshold=9000,currentStanding=5000} end end}
 assert(G:SetTarget(529,7));assert(G:Remaining(529,7)==16000);assert(not G:Complete({action="REPUTATION",factionId=529}));assert(not G:Complete({action="REPUTATION",factionId=999}));assert(G:SetTarget(529,5));assert(G:Complete({action="REPUTATION",factionId=529}));C_Reputation=nil
end)
v6("acquire equip and attune use evidence",function()
 GetItemCount=function(id)return id==1 and 3 or 0 end;assert(G:Complete({action="ACQUIRE",itemId=1,count=3}));assert(not G:Complete({action="ACQUIRE",itemId=1,count=4}));GetItemCount=nil
 GetInventoryItemID=function(_,slot) if slot==16 then return 2 end end;assert(G:Complete({action="EQUIP",itemId=2}));assert(not G:Complete({action="EQUIP",itemId=3}));GetInventoryItemID=nil
 done[1234]=true;assert(G:Complete({action="ATTUNE",questId=1234}));assert(not G:Complete({action="ATTUNE",questId=1235}));done[1234]=nil
end)
v6("role stat score and unknown stat handling",function() GetItemStats=function(link) if link=="a" then return {ITEM_MOD_STAMINA_SHORT=10} elseif link=="b" then return {ITEM_MOD_INTELLECT_SHORT=10} end end;assert(G:RoleScore("a","tank")==20);assert(G:RoleScore("b","healer")==15);assert(not G:RoleScore("missing","tank"));GetItemStats=nil end)
v6("recommendations exclude wrong faction and low level",function() local level=UnitLevel;UnitLevel=function()return 60 end;local rows=G:Recommendations();assert(#rows>0);for _,r in ipairs(rows)do assert(r.guide.faction=="Alliance") end;UnitLevel=level;assert(#G:Recommendations()==0) end)
v6("invalid new action metadata rejected",function()local g={id="x",title="x",steps={{action="ACQUIRE",zoneMapId=1,x=1,y=1}}};assert(not E:ValidateRouteData(g));g.steps[1].action="REPUTATION";g.steps[1].factionId=529;g.steps[1].standing=9;assert(not E:ValidateRouteData(g));g.steps[1].standing=7;assert(E:ValidateRouteData(g))end)
v6("all 136 guides validation and serialization",function()
 local report=E:ValidateAllGuides();print("DEV6 validation",report.totalGuides,report.totalSteps,#report.issues);for _,e in ipairs(report.issues) do print(e)end;assert(report.totalGuides==136 and #report.issues==0)
 for _,g in pairs(E:GetAllGuides())do local data=assert(E:ExportGuideToString(g));assert(E:ExportGuideToString(assert(E:ParseGuideString(data)))==data) end
end)
v6("Endgame material inventory and reference rewards",function()
 assert(#E:RewardCandidates()==65);local g=E:GetGuide("endgame_alliance_raid_prep");GetItemCount=function()return 0 end;local m=G:Materials(g);assert(#m>0);for _,r in ipairs(m)do assert(r.remaining==r.need)end;GetItemCount=nil
end)
v6("static applicable cache and dynamic branch filters",function()
 local g=E:GetGuide("campaign_alliance_westfall_12_20");assert(g and g.choices);local a=E:GetApplicableIndices(g);local b=E:GetApplicableIndices(g);assert(#a==#b and a~=b);for i,v in ipairs(a)do assert(v==b[i])end
end)
print("DEV6 additional cases passed:",n6)
if AUDIT_PATH then dofile(TEST_DIR.."/inventory.lua") end
-- DEV7: use the same simulated engine, explicitly load new extensions and packs.
core('AdaptiveProgress.lua')
local A=E.Adaptive; local n7=0
local function v7(name,fn) fn();n7=n7+1;print('PASS DEV7 '..name) end
v7('catalog discovery and deferred pack load',function()
 local id='professions_mining_alliance';assert(not E:GetGuide(id));assert(E.AdaptiveCatalog[id]);assert(E:EnsureGuideLoaded(id));assert(E:GetGuide(id));assert(E:EnsureGuideLoaded('fx_crates_alliance'));assert(E:EnsureGuideLoaded('pack_dc_dungeon_ragefire_chasm'))
end)
v7('all supplemental guides excluded from leveling',function()
 local n=0;for _,g in pairs(E:GetAllGuides()) do if g.pack=='professions' or g.pack=='forever_extras' or g.pack=='dungeons_classes' then assert(E:IsSideGuide(g),g.id);n=n+1 end end;assert(n==94,n)
end)
v7('dynamic map hint accepts valid map, rejects partial and invalid coordinates',function()
 local g={id='hint',title='Hint',steps={{action='ACCEPT',questId=123,gameWaypoint=true,zoneMapId=213}}};assert(E:ValidateRouteData(g));g.steps[1].x=.1;assert(not E:ValidateRouteData(g));g.steps[1].x=nil;g.steps[1].zoneMapId=-1;assert(not E:ValidateRouteData(g))
end)
v7('skill rank, cap and manual recipe completion',function()
 local old,oldcap=E.Branches.GetProfessionSkill,E.Branches.GetProfessionCap;local rank,cap=50,75
 E.Branches.GetProfessionSkill=function()return rank end;E.Branches.GetProfessionCap=function()return cap end
 assert(A:Complete({action='LEARN_PROFESSION',skillName='Mining'}));assert(not A:Complete({action='TRAIN_RANK',skillName='Mining',skillCap=150}));cap=150;assert(A:Complete({action='TRAIN_RANK',skillName='Mining',skillCap=150}));assert(not A:Complete({action='SKILL_TARGET',skillName='Mining',skillTarget=65}));rank=65;assert(A:Complete({action='SKILL_TARGET',skillName='Mining',skillTarget=65}));assert(not A:Complete({action='LEARN_RECIPE',skillName='Mining'}));rank=nil;cap=nil;assert(not A:Complete({action='SKILL_TARGET',skillName='Mining',skillTarget=65}));E.Branches.GetProfessionSkill=old;E.Branches.GetProfessionCap=oldcap
end)
v7('inventory hand-in requires new focused quest receipt',function()
 local g=E:GetGuide('fx_crates_alliance');local s=g.steps[3];assert(s.action=='HANDIN');assert(E:SelectGuide(g.id,3));done[s.questId]=true;GetItemCount=function() return 10 end;assert(not A:Complete(s,g,3));assert(not E:IsStepDone(g,3));A:RecordHandin(s.questId+1);assert(not A:Complete(s,g,3));A:RecordHandin(s.questId);assert(A:Complete(s,g,3));A:ClearReceipts(g.id);assert(not A:Complete(s,g,3));done[s.questId]=nil;GetItemCount=nil
end)
v7('activity candidates use quantities and do not treat bag as completion',function()
 local g=E:GetGuide('fx_writs_alliance');local found;for i,s in ipairs(g.steps)do if s.action=='HANDIN' and s.itemId==8069 then found=i;assert(s.count==200)end end;assert(found)
 GetItemCount=function(id)return id==8069 and 199 or 0 end;for _,r in ipairs(A:Activities())do assert(r.s.itemId~=8069)end
 GetItemCount=function(id)return id==8069 and 200 or 0 end;local ok=false;for _,r in ipairs(A:Activities())do if r.g==g and r.i==found then ok=true end end;assert(ok);GetItemCount=nil
end)
v7('material plan sums duplicate inputs and reports shortages',function()
 GetItemCount=function()return 4 end;local r=A:MaterialPlan(3,{{id=1,count=2},{id=1,count=1}});assert(#r==1 and r[1].need==9 and r[1].missing==5);assert(#A:MaterialPlan(0,{})==0);GetItemCount=nil
end)
v7('event availability cannot be completed from location alone',function()
 local g=E:GetGuide('professions_fishing_contest');local s=g.steps[1];assert(s.action=='EVENT_WAIT');assert(not A:Complete(s,g,1));onquest[8194]=true;assert(A:Complete(s,g,1));onquest[8194]=nil
end)
v7('invalid adaptive action data rejected',function()
 local g={id='bad',title='Bad',steps={{action='SKILL_TARGET',skillName='Mining',skillTarget=-2}}};assert(not E:ValidateRouteData(g));g.steps[1].skillTarget=65;assert(E:ValidateRouteData(g));g.steps[1].loopStart=9;assert(not E:ValidateRouteData(g))
end)
v7('all original 224 and six new starter guides pass internal AG2 round-trip',function()
 local r=E:ValidateAllGuides();print('DEV7 full validation',r.totalGuides,r.totalSteps,#r.issues);for _,err in ipairs(r.issues)do print(err)end;assert(r.totalGuides==230 and #r.issues==0)
 local n=0;for _,g in pairs(E:GetAllGuides())do local text,why=E:ExportGuideToString(g);assert(text,g.id..': '..tostring(why));assert(E:ExportGuideToString(assert(E:ParseGuideString(text)))==text,g.id);n=n+1 end;assert(n==230)
end)
v7('live recipe reader omits unresolved ingredients',function()
 GetNumTradeSkills=function()return 2 end;GetTradeSkillInfo=function(i)return 'Recipe '..i,'optimal' end;GetTradeSkillNumReagents=function()return 1 end;GetTradeSkillReagentInfo=function()return 'Ore','icon',3 end;GetTradeSkillReagentItemLink=function(i)return i==1 and '|Hitem:123:0|h[Ore]|h' or nil end
 local rows=A:CaptureRecipes();assert(#rows==1 and rows[1].items[1].id==123 and rows[1].items[1].count==3);GetNumTradeSkills=nil;GetTradeSkillInfo=nil;GetTradeSkillNumReagents=nil;GetTradeSkillReagentInfo=nil;GetTradeSkillReagentItemLink=nil
end)
print('DEV7 additional cases passed:',n7)
if AUDIT_PATH then dofile(TEST_DIR..'/inventory.lua') end
v7('gathering loops stop on skill target and known cap',function()
 local g=E:GetGuide('professions_mining_alliance');local i,s
 for idx,st in ipairs(g.steps)do if st.action=='GATHER_LOOP' then i,s=idx,st;break end end
 local oldSkill,oldCap,oldDist=E.Branches.GetProfessionSkill,E.Branches.GetProfessionCap,E.GetDistanceToStep;local rank,cap=45,75
 E.Branches.GetProfessionSkill=function()return rank end;E.Branches.GetProfessionCap=function()return cap end;E.GetDistanceToStep=function()return 1 end
 E:SelectGuide(g.id,i);assert(A:MaybeLoop(s,g,i));assert(AetherGuideCharDB.stepIndex==s.loopStart)
 rank=65;assert(not A:MaybeLoop(s,g,i));assert(A:Complete(s,g,i));rank=45;cap=45;assert(not A:MaybeLoop(s,g,i));E.Branches.GetProfessionSkill=oldSkill;E.Branches.GetProfessionCap=oldCap;E.GetDistanceToStep=oldDist
end)
v7('dungeon run: a part-cleared run carries on; a cleared or old one starts over',function()
 core('Walkthrough.lua');local W=E.Walkthrough;local g=E:GetGuide('pack_dc_dungeon_ragefire_chasm');assert(W:FindFor(389,213)==g);assert(not W:BossDown(g,nil,'Oggleflint',99999));assert(W:BossDown(g,nil,'Oggleflint',11517)==1);assert(W:IsKilled(g,1));assert(not W:MaybeNewRun(g));local r=W:Run(g);for i in ipairs(g.bosses)do r.killed[i]=true end;assert(W:MaybeNewRun(g));assert(not W:IsKilled(g,1));W:BossDown(g,nil,'Oggleflint',11517);W:Run(g).at=-999999;assert(W:MaybeNewRun(g));W:BossDown(g,nil,'Oggleflint',11517);E:SelectGuide(g.id,1);assert(A:ResetDungeon());assert(not W:IsKilled(g,1))
end)
v7('activity interruption preserves previous route focus',function()
 local g=E:GetGuide('campaign_alliance_westfall_12_20');assert(g);E:SelectGuide(g.id,1);local old=select(2,E:GetActiveStep());local crate=E:GetGuide('fx_crates_alliance');assert(A:Interrupt(crate,3));assert(E:GetActiveGuide().id==crate.id);assert(A:Return());assert(E:GetActiveGuide().id==g.id and select(2,E:GetActiveStep())==old)
end)
v7('raid readiness includes completed guides as evidence, not recommendation score',function()
 local old=UnitLevel;UnitLevel=function()return 60 end;local rows=E.Endgame:Readiness();assert(#rows==10);for _,r in ipairs(rows)do assert(r.guide.faction=='Alliance' and r.total>=r.done and r.unknown>=0)end;UnitLevel=old
end)
print('DEV7 final additional cases passed:',n7)
