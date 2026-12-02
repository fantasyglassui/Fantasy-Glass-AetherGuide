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
for _,f in ipairs({"Registry.lua","Core.lua","Development.lua","Theme.lua","Importer.lua","RouteCodec.lua","Branches.lua","Comms.lua"}) do core(f) end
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
if AUDIT_PATH then dofile(TEST_DIR.."/audit.lua"); dofile(TEST_DIR.."/inventory.lua") end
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
 AetherGuideCharDB.skippedSteps[route.id]={[2]=true}; AetherGuideCharDB.choiceProgress[route.id]={a={anchor=3,skipped={[2]=true}}}
 table.insert(route.steps,2,step("TRAVEL",44)); E:ReconcileRouteLayout(route)
 assert(AetherGuideCharDB.stepIndex==2 and AetherGuideCharDB.guideProgress[route.id]==2)
 assert(AetherGuideCharDB.skippedSteps[route.id][3] and not AetherGuideCharDB.skippedSteps[route.id][2]); assert(AetherGuideCharDB.choiceProgress[route.id].a.anchor==2)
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

-- New generator-specific drafts, provided only for offline tests.
if os.getenv('AG_GENERATOR_DEMO') then
    local examples=os.getenv('AG_GENERATOR_DEMO')
    local count=0
    for _,f in ipairs({'normal.lua','hardcore.lua'}) do
        assert(loadfile(examples..'/'..f))()
    end
    for _,id in ipairs({'generated_synthetic_demo','generated_synthetic_hardcore_demo'}) do
        local draft=assert(E:GetGuide(id))
        local valid,why=E:ValidateRouteData(draft); assert(valid,why)
        local encoded=assert(E:ExportGuideToString(draft)); local decoded=assert(E:ParseGuideString(encoded)); assert(E:ExportGuideToString(decoded)==encoded)
        count=count+1
    end
    print('Generator drafts: '..count..'/2 passed real engine schema validation and AG2 round trip')
end

if os.getenv('AG_STUDIO_DRAFTS') then
    local files = os.getenv('AG_STUDIO_DRAFTS')
    local count = 0
    for f in io.lines(files) do
        local before={}
        for _,g in pairs(E:GetAllGuides()) do before[g.id]=true end
        assert(loadfile(f))()
        local added=0
        for _,g in pairs(E:GetAllGuides()) do
            if not before[g.id] then
                local valid,why=E:ValidateRouteData(g);assert(valid,why)
                local encoded=assert(E:ExportGuideToString(g)); local decoded=assert(E:ParseGuideString(encoded)); assert(E:ExportGuideToString(decoded)==encoded)
                added=added+1;count=count+1
            end
        end
        assert(added>0,'No new Studio guide registered: '..f)
    end
    print('Studio drafts:',count,'passed real engine schema validation and AG2 round trip')
end
