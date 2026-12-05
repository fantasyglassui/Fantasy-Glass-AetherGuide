local commands = {}
local noop = function() end
local build = "123"
GetBuildInfo = function() return "1.16.1", build end
AetherGuideCharDB = {}
AetherGuide = {
    L = setmetatable({}, {__index = function(_, k) return k end}),
    RegisterSlash = function(_, name, callback) commands[name] = callback end,
    RegisterSetting = noop, RegisterNoteLine = noop, RegisterCallback = noop,
    Guard = function(_, _, callback) return callback end,
}
local frames = {}
CreateFrame = function()
 local f = {events={}}
 function f:RegisterEvent(event)
  if event=="COMBAT_LOG_EVENT_UNFILTERED" then error("Unsupported on mock build") end
  self.events[event]=true
 end
 function f:UnregisterEvent(event) self.events[event]=nil end
 function f:SetScript(key,fn) self[key]=fn end
 frames[#frames+1]=f
 return f
end
local E = AetherGuide
local step = { stepId = "same-id", action = "TRAVEL", x = 1, y = 3 }
local guide = { id = "example", title = "Example", kind = "walkthrough", steps = {step, {action = "BOSS"}}, bosses = {{name = "First"}} }
local current = step
function E:GetActiveStep() return current, 1, guide end
dofile("RouteCodec.lua")
dofile("RouteValidation.lua")
local validation = E.RouteValidation
assert(validation:Summary(guide).unchecked == 2)
assert(validation:Record("pass"))
assert(validation:Summary(guide).pass == 1)
assert(validation:Record("fail", "Wrong | entrance"))
assert(validation:Summary(guide).fail == 1)
assert(AetherGuideCharDB.routeVerification.example[1].note == "Wrong   entrance")
step.x = 2
assert(validation:Summary(guide).stale == 1)
assert(E:StableStepIdentity(step) == "id:same-id")
step.x = 1
build = "124"
assert(validation:Summary(guide).stale == 1)
current = {stepId = step.stepId}
assert(not validation:Record("pass"))
current = step
assert(validation:Record("pass"))
assert(validation:Summary(guide).pass == 1)
commands.routeverify("")
print("Route verification checks passed")

dofile("Repeatable.lua")
dofile("Walkthrough.lua")
local route = {id = "route"}
local active = route
function E:GetActiveGuide() return active end
function E:GetAllGuides() return {guide} end
function E:GetGuide(id) if id == route.id then return route end end
function E:IsRouteGuide(candidate) return candidate == route end
function E:SelectGuide(id) assert(id == guide.id); active = guide; return true end
E.passedPoint = { example = 2 }
E.completedQuests = {}
AetherGuideCharDB.guideProgress = {example = 2, route = 7}
AetherGuideCharDB.skippedSteps = {example = {[1] = true}}
AetherGuideCharDB.pathProgress = {example = {test = 2}}
AetherGuideCharDB.walkthroughRuns = {example = {at = 0, killed = {[1] = true}}}
local cleared
function E:ClearStepFlags(id) cleared = id end
guide.instanceId = 36
assert(E.Walkthrough:FindFor(36) == guide)
E.Walkthrough:Open(guide)
assert(cleared == guide.id and E.passedPoint.example == 0)
assert(AetherGuideCharDB.guideProgress.example == nil and AetherGuideCharDB.guideProgress.route == 7)
assert(AetherGuideCharDB.skippedSteps.example == nil and AetherGuideCharDB.pathProgress.example == nil)
assert(not E.Walkthrough:IsKilled(guide, 1))
assert(AetherGuideCharDB.walkthroughReturn.guideId == route.id)
print("Dungeon fresh-run checks passed")

-- Exercise the source attribution with a mixture of bosses, non-bosses and containers.
E.Plain = function(v) return v end
E.ItemName = function(_, id) return "#" .. id end
dofile("DungeonLoot.lua")
dofile("DungeonFloorView.lua")
local dungeon = { id="ragefire", title="Ragefire", kind="walkthrough", instanceId=389, mapIds={213}, bosses={
    {name="Oggleflint", npcId=11517}, {name="Taragaman", npcId=11520},
    {name="Jergosh", npcId=11518}, {name="Bazzalan", npcId=11519}} }
E.GetAllGuides = function() return {dungeon} end
E.registryRevision = 2
IsInInstance = function() return true, "party" end
GetInstanceInfo = function() return nil,nil,nil,nil,nil,nil,nil,389 end
C_Map = { GetBestMapForUnit=function() return 213 end, GetMapInfo=function() return {name="Ragefire Chasm"} end }
GetNumLootItems = function() return 4 end
GetLootSlotLink = function(slot) if slot ~= 3 then return "item:" .. (slot==1 and 272999 or 4932) end end
GetLootSourceInfo = function(slot)
    if slot==1 then return "Creature-0-a-b-c-11517-s",1,"Creature-0-a-b-c-9999-s",2
    elseif slot==2 then return "GameObject-0-a-b-c-11518-s",1
    elseif slot==4 then return "Creature-0-a-b-c-11518-s",0 end
end
local rows = {}
E.DungeonLoot:AddRows(rows,dungeon)
assert(#rows==4 and rows[1].text:match("3 items, 0 seen"))
E.DungeonLoot:Capture()
E.DungeonLoot:Capture()
local observed=AetherGuideCharDB.dungeonLootSources.ragefire
assert(observed[11517][272999]==true and observed[11518]==nil and observed[9999]==nil)
rows={}
E.DungeonLoot:AddRows(rows,dungeon)
assert(#rows==4 and rows[1].text:match("3 items, 1 seen"))
E.Adaptive={Open=noop}
rows[1].onClick()
rows={};E.DungeonLoot:AddRows(rows,dungeon)
local found=false
for _,v in ipairs(rows) do if v.text=="Seen on the boss: #272999" then found=true end end
assert(#rows==7 and found)
rows={}
GetSubZoneText=function() return "Test room" end
E.Walkthrough:RouteRows(rows,dungeon)
assert(rows[2].text=="Current area: Test room" and rows[3].text=="Current map: Ragefire Chasm")
assert(rows[#rows].text:match("ramp up"))
print("Dungeon loot attribution and landmarks passed")

dofile("AdaptiveProgress.lua")
C_TradeSkillUI = {
    GetAllRecipeIDs = function() return {1,2,3,4,5} end,
    GetRecipeInfo = function(id) return {name=tostring(id), learned=({true,true,false,true})[id], relativeDifficulty=0} end,
    GetRecipeSchematic = function(id)
        local slots = {}
        if id~=4 then slots[1]={quantityRequired=2, required=true, reagentType=1,reagents={{itemID=2589}}} end
        if id==2 then slots[2]={quantityRequired=1, required=true, reagentType=2} end
        return {reagentSlotSchematics=slots}
    end,
}
GetNumTradeSkills=function() return 0 end
GetTradeSkillInfo=noop; GetTradeSkillNumReagents=noop; GetTradeSkillReagentInfo=noop; GetTradeSkillReagentItemLink=noop
local recipes=E.Adaptive:CaptureRecipes()
assert(#recipes==1 and recipes[1].recipeID==1 and recipes[1].items[1].count==2)
print("Learned recipe and material checks passed")

-- Exercise both legacy windows and /ag saverecipes, including a linked profession.
do
 local modern=C_TradeSkillUI; C_TradeSkillUI=nil
 E.RegisterStepCondition=noop
 dofile("Branches.lua")
 E.L.Enchanting="Verzauberkunst"
 GetProfessions=function() return nil,5 end
 GetProfessionInfo=function() return "Verzauberkunst",nil,170,225,nil,nil,333 end
 GetNumSkillLines=function() return 2 end
 GetSkillLineInfo=function(i) return i==1 and "Verzauberkunst" or "En-têtes",false,nil,150,nil,nil,150 end
 E.Branches:ReadProfessions()
 assert(E.Branches:GetProfessionSkill("Enchanting")==170 and E.Branches:GetProfessionCap("Verzauberkunst")==225)
 GetProfessions=nil;E.Branches:ReadProfessions()
 assert(E.Branches:GetProfessionCap("Enchanting")==150 and E.Branches:GetProfessionSkill("Verzauberkunst")==150)
 dofile("GuideEvidence.lua")
 local reads=0
 local id=7418
 GetNumTradeSkills=function() return 3 end
 GetTradeSkillInfo=function(i) return i==1 and "Header" or "Spell",i==1 and "header" or "optimal" end
 GetTradeSkillRecipeLink=function(i) reads=reads+1;return i==2 and ("|Henchant:"..id.."|h[test]|h") or "|Hitem:9999|h[product]|h" end
 GetTradeSkillNumReagents=function() return 1 end
 GetTradeSkillReagentInfo=function() return "Dust",nil,3 end
 GetTradeSkillReagentItemLink=function() return "|Hitem:10940|h[Dust]|h" end
 GetTradeSkillLine=function() return "Verzauberkunst" end
 local function learned(spell) return E.Adaptive:Complete({action="LEARN_RECIPE",recipeId=spell}) end
 assert(learned(id) and not learned(9999))
 local previous=reads;assert(learned(id) and reads==previous)
 id=7771
 local frame
 for _,v in ipairs(frames) do if v.events.CRAFT_UPDATE then frame=v end end
 assert(frame);frame:OnEvent("TRADE_SKILL_UPDATE")
 assert(learned(7771) and not learned(7418))
 commands.saverecipes("Enchanting")
 local saved=AetherGuideCharDB.evidence.recipes["Enchanting:7771"]
 assert(saved.id==7771 and saved.items[1].id==10940 and saved.items[1].count==3)
 IsTradeSkillLinked=function() return 1 end
 assert(not learned(7771) and #E.Adaptive:CaptureRecipes()==0)
 IsPlayerSpell=function(i) return i==7771 end
 assert(learned(7771));IsPlayerSpell=nil;IsTradeSkillLinked=nil
 GetNumTradeSkills=function() return 0 end
 GetNumCrafts=function() return 2 end
 GetCraftInfo=function(i) return "Enchant","",i==1 and "header" or "easy" end
 GetCraftRecipeLink=function() return "|Hspell:7420|h[Enchant]|h" end
 GetCraftNumReagents=GetTradeSkillNumReagents;GetCraftReagentInfo=GetTradeSkillReagentInfo;GetCraftReagentItemLink=GetTradeSkillReagentItemLink
 GetCraftSkillLine=function() return "Verzauberkunst" end
 GetTradeSkillLine=function() return "UNKNOWN" end
 frame:OnEvent("CRAFT_SHOW")
 assert(learned(7420))
 commands.saverecipes("Enchanting")
 assert(AetherGuideCharDB.evidence.recipes["Enchanting:7420"].difficulty=="easy")
 GetNumCrafts=function() return 0 end;frame:OnEvent("CRAFT_CLOSE")
 assert(not learned(7420))
 C_TradeSkillUI=modern
 C_TradeSkillUI.IsTradeSkillGuild=function() return true end
 assert(not learned(1) and #E.Adaptive:CaptureRecipes()==0)
 C_TradeSkillUI.IsTradeSkillGuild=nil
 assert(learned(1) and not learned(3))
 E.L.Enchanting=nil
 print("Legacy trade, enchant, modern recipe ownership, localized rank caps and slash saves passed")
end

-- Evaluate every guide payload in the shipping TOCs and run its production codec.
local count, steps, dungeons, firstAid = 0, 0, 0, 0
local seen={}
local rosterEntries, numericBosses, extraRosters = 0, 0, 0
local instances={}
E.API_VERSION=1
E.ENGINE_VERSION=30000
E.RegisterModule=noop
function E:RegisterGuide(g)
    assert(not seen[g.id],g.id);seen[g.id]=g
    local ok, why=self:ValidateRouteData(g)
    assert(ok,g.id.." "..tostring(why))
    local encoded=assert(self:ExportGuideToString(g))
    local decoded=assert(self:ParseGuideString(encoded))
    assert(self:ExportGuideToString(decoded)==encoded)
    count=count+1;steps=steps+#g.steps
    if g.kind=="walkthrough" then
        dungeons=dungeons+1;assert(g.instanceId and not instances[g.instanceId])
        instances[g.instanceId]=true
        local encounterIds={}
        if g.encounterRoster then extraRosters=extraRosters+1 end
        for _,boss in ipairs(g.bosses) do
            rosterEntries=rosterEntries+1
            if boss.npcId then numericBosses=numericBosses+1 end
            if g.encounterRoster then
                assert(boss.encounterId and not encounterIds[boss.encounterId])
                encounterIds[boss.encounterId]=true
            end
        end
        local rows={};E.DungeonLoot:AddRows(rows,g)
        E.Walkthrough:RouteRows(rows,g)
    end
    if g.id:find("^professions_firstaid_") then
        local rank,cap=1,75
        local expected={[3276]=40,[3277]=80,[3278]=115,[7928]=150,[7929]=180,[10840]=210,[10841]=240,[18629]=260,[18630]=290}
        for _,s in ipairs(g.steps) do
            if s.action=="LEARN_RECIPE" then assert(expected[s.recipeId]==rank,g.id.." recipe gate");expected[s.recipeId]=nil
            elseif s.action=="SKILL_TARGET" then assert(rank<s.skillTarget and s.skillTarget<=cap,g.id.." cap");rank=s.skillTarget
            elseif s.action=="TRAIN_RANK" then assert(cap<s.skillCap);cap=s.skillCap end
        end
        assert(rank==300 and not next(expected));firstAid=firstAid+1
    end
end
function E:AddModuleChunk(module,name,source)
    local fn=assert((loadstring or load)(source,"@"..module.."/"..name))
    if source:find("AetherGuide:RegisterGuide(",1,true) or name=="DungeonFloorData.lua" or name=="DungeonLootData.lua" then fn() end
end
for _,path in ipairs({"AetherGuide.toc","../AetherGuide_Content/AetherGuide_Content.toc"}) do
    local base=path:match("(.*/)") or ""
    for line in io.lines(path) do
        line=line:gsub("\r","")
        if line:find("^Modules/.*%.lua$") or line:find("^AetherGuide_Starter/.*%.lua$") then dofile(base..line) end
    end
end
assert(firstAid==2 and dungeons==28 and extraRosters==9 and rosterEntries==229 and numericBosses==226)
print(("%d roster entries, %d source NPC IDs, %d restored dungeon rosters"):format(rosterEntries,numericBosses,extraRosters))
print(("%d guides, %d steps, %d walkthroughs passed validation and AG2 round trips"):format(count,steps,dungeons))

local limits = {
    [2152] = {1,60},
    [2158] = {90,125},
    [2397] = {60,95},
    [2660] = {1,55},
    [2668] = {85,150},
    [2963] = {1,50},
    [3171] = {90,160},
    [3320] = {25,85},
    [3501] = {140,190},
    [3756] = {54,100},
    [3816] = {35,70},
    [3839] = {100,120},
    [3871] = {135,155},
    [3918] = {1,40},
    [3923] = {30,90},
    [3934] = {100,160},
    [3953] = {145,195},
    [3961] = {170,210},
    [3977] = {60,120},
    [6617] = {60,130},
    [7156] = {166,205},
    [7183] = {1,95},
    [7223] = {185,210},
    [7418] = {1,25},
    [7420] = {15,110},
    [7752] = {1,85},
    [7755] = {100,180},
    [7771] = {70,150},
    [7827] = {50,130},
    [7828] = {175,230},
    [7845] = {140,205},
    [8760] = {120,140},
    [8776] = {15,85},
    [8791] = {150,190},
    [8799] = {178,200},
    [9928] = {194,220},
    [9964] = {210,250},
    [10507] = {198,220},
    [10548] = {220,245},
    [11450] = {195,255},
    [11467] = {240,295},
    [12046] = {75,110},
    [12053] = {193,225},
    [12596] = {210,250},
    [12621] = {245,285},
    [13501] = {130,195},
    [13661] = {180,240},
    [13815] = {210,270},
    [16644] = {244,270},
    [16653] = {261,295},
    [16662] = {286,315},
    [17570] = {280,335},
    [18241] = {225,305},
    [18402] = {215,255},
    [18420] = {234,275},
    [18446] = {257,300},
    [19063] = {250,290},
    [19087] = {282,310},
    [19791] = {260,300},
    [19795] = {275,315},
    [20649] = {125,135},
    [25127] = {250,280},
    [25128] = {275,305},
    [1255048] = {235,275},
    [1255096] = {135,175},
}

local pathCount,stopCount,variants,covered,pairsCount = 0,0,0,0,0
local floorIds = {}
local skills,stages = 0,0
for _,g in pairs(seen) do
 if g.id:find("^professions_crafting_") or g.id=="professions_cooking_fish" then
  local skill,cap,lastRecipe=1,0,nil
  local stepsSeen={}
  for _,s in ipairs(g.steps) do
   assert(not stepsSeen[s.stepId]);stepsSeen[s.stepId]=true
   if s.action=="TRAIN_RANK" then assert(s.skillCap==cap+75);cap=s.skillCap
   elseif s.action=="LEARN_RECIPE" then
    assert(limits[s.recipeId] and skill>=limits[s.recipeId][1] and s.stageTarget>skill)
   elseif s.action=="SKILL_TARGET" then
    local l=assert(limits[s.recipeId])
    assert(skill>=l[1] and skill<s.skillTarget and s.skillTarget<=l[2] and s.skillTarget<=cap,g.id)
    assert(s.note:find("Each craft uses ",1,true))
    if s.recipeId~=lastRecipe then stages=stages+1 end
    lastRecipe=s.recipeId;skill=s.skillTarget
   end
  end
  skills=skills+1;assert(skill==300)
 elseif g.kind=="walkthrough" then
  local routes=assert(E.DungeonFloors[g.instanceId],g.id)
  for _,r in ipairs(routes) do
   variants=variants+1;assert(#r.floors>0)
   for _,f in ipairs(r.floors) do
    floorIds[f.id]=true;assert(#f.paths+#f.stops>0)
    for _,p in ipairs(f.paths) do
     assert(#p%2==1 and #p>=5);pathCount=pathCount+1
     for i=2,#p do assert(p[i]>=0 and p[i]<=1000) end
    end
    for _,stop in ipairs(f.stops) do
     assert(stop[1]~="" and stop[3]>=0 and stop[3]<=1000 and stop[4]>=0 and stop[4]<=1000)
     stopCount=stopCount+1
    end
   end
  end
  for _,boss in ipairs(g.bosses) do
   local items=E.DungeonLootReference[g.instanceId][boss.npcId] or (E.DungeonLootByEncounterName[g.instanceId] or {})[boss.name]
   if items then
    covered=covered+1;local dup={}
    for _,id in ipairs(items) do assert(id>0 and not dup[id]);dup[id]=true;pairsCount=pairsCount+1 end
   end
  end
 end
end
local unique=0;for _ in pairs(floorIds) do unique=unique+1 end
assert(skills==7 and variants==38 and pathCount==127 and stopCount==297 and unique==71)
assert(covered==228 and pairsCount==1520)
print(("%d crafting routes, %d recipe stages; %d route variants on %d floors; %d listed drops across %d encounter entries"):format(skills,stages,variants,unique,pairsCount,covered))

-- Use the real calibration slash command and real evaluator, with a deterministic clock.
local clocks=0
debugprofilestop=function() clocks=clocks+2;return clocks end
local scripts={}
CreateFrame=function() local f={RegisterEvent=noop,RegisterUnitEvent=noop,SetScript=function(self,key,fn) self[key]=fn end};scripts[#scripts+1]=f;return f end
SlashCmdList={}
GetTime=function() return 10 end
UnitLevel=function() return 5 end
UnitXP=UnitLevel;UnitXPMax=UnitLevel
dofile("Core.lua")
dofile("Calibration.lua")
E.GetActiveStep=function() return nil,nil,nil end
E.GetActiveGuide=function() return nil end
E.IsSmartOrderOn=function() return false end
local fps, tick, cancels=60,nil,0
GetFramerate=function() return fps end
C_Timer={NewTicker=function(interval,fn) assert(interval==5);tick=fn;return {Cancel=function() cancels=cancels+1 end} end}
SlashCmdList.AETHERGUIDECALIBRATION("start")
fps=40;tick()
E:EvaluateProgress()
local perf=E.calibrationPerformance
assert(perf.calls==1 and perf.maxMs==2 and perf.totalMs==2)
SlashCmdList.AETHERGUIDECALIBRATION("stop")
E:EvaluateProgress()
assert(not E.calibrationPerformance and perf.calls==1 and clocks==4)
tick();local fpsReport=AetherGuideCalibrationDB.sessions[1].frameRate
assert(cancels==1 and fpsReport.count==2 and fpsReport.total==100 and fpsReport.low==40)
SlashCmdList.AETHERGUIDECALIBRATION("perf")
print("Session timing and idle behavior passed")
dofile("GuideOptimization.lua")
dofile("GuideRouteMetrics.lua")
local optimizer=E.GuideOptimization
local checks=0
E.ReferenceWorld={PlayerPoint=function() checks=checks+1;return 1412,0.1,0.1 end}
E.GuideMapDimensions={[1412]={100,100}}
E.GetSetting=function() return true end
E.GuidePurpose=function() return "starter",true end
local candidates=E.GuideHubCandidates.starter_horde_mulgore_1_12
assert(candidates[42] and not candidates[41])
local hub={id="starter_horde_mulgore_1_12"}
for i=1,10000 do assert(not optimizer:Pick(hub,41,{},41)) end
assert(checks==0)
hub.steps={}
assert(not optimizer:Pick(hub,42,{},42))
assert(checks==1)
print("10,000 non-hub evaluations made zero position queries; an eligible anchor queried position")

dofile("GuideMapDimensions.lua")
dofile("GuideQuality.lua")
dofile("GuideReference.lua")
local hubCount=0
for id,plans in pairs(E.GuideHubCandidates) do
 local g=assert(seen[id],id)
 for first,plan in pairs(plans) do
  assert(optimizer:Signature(g,first,plan[1])==plan[4],id .. " stale hub")
  local used={}
  for _,index in ipairs(plan[5]) do
   assert(index>=first and index<=plan[1] and not used[index])
   assert(optimizer:EligibleStep(g.steps[index],g))
   used[index]=true
  end
  assert(#plan[5]==plan[1]-first+1 and plan[3]>0)
  hubCount=hubCount+1
 end
end
print(("%d stored quest-hub proposals matched the shipping guide signatures and gates"):format(hubCount))

-- Draw the shipping geometry through the normal button callback and check hidden
-- lines from a larger floor cannot leak into the next diagram.
local lineObjects,markerObjects,navButtons={},{},{}
local function mockRegion()
 local obj={hidden=false}
 local function noopMethod() end
 setmetatable(obj,{__index=function() return noopMethod end})
 function obj:Show() self.hidden=false end
 function obj:Hide() self.hidden=true end
 function obj:SetScript(key,fn) self[key]=fn end
 function obj:SetEnabled(v) self.enabled=v end
 function obj:SetText(t) self.value=t end
 function obj:GetText() return self.value end
 function obj:CreateFontString() return mockRegion() end
 function obj:CreateTexture() return mockRegion() end
 function obj:CreateLine()
  local line=mockRegion();lineObjects[#lineObjects+1]=line
  function line:SetStartPoint(_,_,x,y) self.x=x;self.y=y end
  function line:SetEndPoint(_,_,x,y) assert(self.x and self.y and x>=0 and y<=0) end
  return line
 end
 return obj
end
local originalFrame=CreateFrame
UIParent=mockRegion()
CreateFrame=function(t,name,parent,template)
 local o=mockRegion()
 if template=="UIPanelButtonTemplate" then navButtons[#navButtons+1]=o end
 if t=="Button" and template==nil then markerObjects[#markerObjects+1]=o end
 return o
end
local maxLines,maxMarkers,rendered=0,0,0
for _,g in pairs(seen) do
 if g.kind=="walkthrough" then
  local menu={};E:AddDungeonFloorRows(menu,g)
  local index=0
  for _,r in ipairs(E.DungeonFloors[g.instanceId]) do
   index=index+1
   for floorIndex,f in ipairs(r.floors) do
    index=index+1;menu[index].onClick()
    local back,nextFloor=navButtons[1],navButtons[2]
    if #r.floors==1 then assert(back.hidden and nextFloor.hidden)
    else
     assert(not back.hidden and not nextFloor.hidden and back.enabled==(floorIndex>1) and nextFloor.enabled==(floorIndex<#r.floors))
     if floorIndex<#r.floors then
      nextFloor:OnClick();assert(back.enabled and nextFloor.enabled==(floorIndex+1<#r.floors))
      back:OnClick();assert(back.enabled==(floorIndex>1))
     end
    end
    local segments=0;for _,p in ipairs(f.paths) do segments=segments+(#p-3)/2 end
    for j,line in ipairs(lineObjects) do assert(line.hidden==(j>segments)) end
    for j,m in ipairs(markerObjects) do assert(m.hidden==(j>#f.stops));if j<=#f.stops then assert(m.stop==f.stops[j]) end end
    maxLines=math.max(maxLines,segments);maxMarkers=math.max(maxMarkers,#f.stops);rendered=rendered+1
   end
  end
  assert(index==#menu)
 end
end
assert(#lineObjects==maxLines and #markerObjects==maxMarkers and rendered==76)
CreateFrame=originalFrame
print(("%d floor views exercised with pooled lines and markers"):format(rendered))

-- Apply the addon's actual category rules while scanning the full corpus.
dofile("Registry.lua")
local auditGuides,auditLegs,windows,shorter=0,0,0,0
for _,g in pairs(seen) do
 local total=math.max(0,#g.steps-1)
 auditGuides=auditGuides+1;auditLegs=auditLegs+total
 if optimizer:EligibleGuide(g) then
  local first=2
  while first<#g.steps do
   local entries=optimizer:Window(g,first)
   if entries then
    local p=optimizer:StaticPlan(g,first)
    if p then
     assert(p.optimized<=p.baseline+1e-7 and #p.order==#entries)
     windows=windows+1
     if p.saving>1 then shorter=shorter+1 end
     first=entries[#entries].index
    end
   end
   first=first+1
  end
 end
end
print(("%d guides and %d adjacent step pairs audited; %d non-overlapping eligible quest windows had both endpoints, %d had shorter map-distance orders"):format(auditGuides,auditLegs,windows,shorter))

-- Evaluate shortcut proposals using the shipped dry-ground graph. The player's
-- entry and the step after the hub are fixed. No graph work runs in the client.
E.RegisterNavigationTask=noop
dofile("ReferenceWorld.lua")
dofile("TerrainNavigation.lua")
E.ReferenceMapPacks=E.ReferenceMapPacks or {}
function E:AddModuleChunk(_,name,src)
 if name:match("^Map%d+%.lua$") then assert((loadstring or load)(src))() end
end
E.RegisterModule=noop
for i=1,8 do dofile(("Modules/AetherGuide_Terrain%02d.lua"):format(i)) end
local nav=E.TerrainNavigation
local lengths={}
local function dryDistance(a,b)
 if a.map~=b.map then return end
 local z=E.ReferenceWorld:Zone(a.map);if not z then return end
 local ia=nav:Locate(z,a.nx,a.ny);local ib=nav:Locate(z,b.nx,b.ny)
 if not ia or not ib then return end
 if ia==ib then return nav:Distance(z,a.nx,a.ny,b.nx,b.ny) end
 local key=table.concat({a.map,ia,ib},":")
 if lengths[key]==nil then
  local path=nav:Search(z,ia,ib,false)
  lengths[key]=path and path.yards or false
 end
 if lengths[key]==false then return end
 local x,y=nav:XY(z,ia);local u,v=nav:XY(z,ib)
 return nav:Distance(z,a.nx,a.ny,x,y)+lengths[key]+nav:Distance(z,u,v,b.nx,b.ny)
end
local ids={};for id in pairs(seen) do ids[#ids+1]=id end;table.sort(ids)
local computed,additions=0,0
local auditPath=os.getenv("AG_ROUTE_AUDIT")
local auditFile=auditPath and assert(io.open(auditPath,"w"))
for _,id in ipairs(ids) do
 local g=seen[id]
 if optimizer:EligibleGuide(g) then
  local existing=E.GuideHubCandidates[id] or {};local first=2
  while first<#g.steps do
   local straight=optimizer:StaticPlan(g,first)
   if straight and straight.saving>=50 then
    local entries=optimizer:Window(g,first)
    local entry=optimizer:Point(g.steps[first-1]);local exitPoint=optimizer:Point(g.steps[straight.last+1])
    local checked=optimizer:Optimize(entries,entry,exitPoint,dryDistance)
    if checked and checked.saving>=50 then
     computed=computed+1
     local overlaps=false
     for a,v in pairs(existing) do if first<=v[1] and a<=checked.last then overlaps=true end end
     if not overlaps then
      additions=additions+1
      if auditFile then auditFile:write(table.concat({id,first,checked.last,entry.map,("%.3f"):format(checked.saving),optimizer:Signature(g,first,checked.last),table.concat(checked.order,",")},"\t"),"\n") end
     end
     first=checked.last
    end
   end
   first=first+1
  end
 end
end
if auditFile then auditFile:close() end
print(("%d non-overlapping hub orders saved at least 50 estimated yards against the dry-ground graph; %d additional proposals"):format(computed,additions))

-- Load both revised packs with their shipping transaction loader and registration
-- order. Verify the Hall boss action uses the current run's encounter state.
E.DungeonFloors=nil;E.DungeonLootReference=nil
dofile("Modules.lua")
local mod="../AetherGuide_Content/Modules/"
-- Built releases bundle the floor and loot data inside AetherGuide_DungeonsAndClasses.
for _,n in ipairs({"DungeonsAndClasses","DungeonFloorData","DungeonLootData","Professions"}) do local f=io.open(mod.."AetherGuide_"..n..".lua") if f then f:close() dofile(mod.."AetherGuide_"..n..".lua") end end
assert(E.DungeonFloors==nil and E.DungeonLootReference==nil)
assert(E:LoadModule("AetherGuide_DungeonsAndClasses"))
assert(E:LoadModule("AetherGuide_Professions"))
assert(E:LoadModule("AetherGuide_DungeonsAndClasses"))
local hall=assert(E:GetGuide("pack_dc_dungeon_hall_of_thanes"))
assert(E.DungeonFloors[hall.instanceId] and E.DungeonLootReference[hall.instanceId])
assert(E:GetGuide("professions_cooking_fish").steps[1].skillName=="Cooking")
dofile("EndgameProgress.lua")
assert(not E.Endgame:Complete(hall.steps[2],hall,2))
E.GetActiveStep=function() return hall.steps[2],2,hall end
local advanced=0
E.EvaluateProgress=function() advanced=advanced+1 end
assert(E.Walkthrough:BossDown(hall,3493,nil,nil)==1)
assert(E.Endgame:Complete(hall.steps[2],hall,2) and advanced==1)
assert(not E.Endgame:Complete(hall.steps[3],hall,3))
print("Shipping module load, repeat load and Hall of Thanes boss progression passed")

-- Every encounter ID maps to exactly one boss in the instance, including variants.
do
 local n,variants=0,0
 for _,g in pairs(seen) do if g.kind=="walkthrough" then
  local used={}
  for i,b in ipairs(g.bosses) do if b.encounterId then
   n=n+1;assert(not used[b.encounterId] and E.Walkthrough:BossForEncounter(g,b.encounterId)==i)
   used[b.encounterId]=true
   for _,id in ipairs(b.alternateEncounterIds or {}) do
    variants=variants+1;assert(not used[id] and E.Walkthrough:BossForEncounter(g,id)==i);used[id]=true
   end
  else assert(b.npcId) end end
 end end
 assert(n==221 and variants>20)
 print(("%d roster entries with encounter IDs; %d alternate IDs uniquely resolved"):format(n,variants))
end

-- Dispatch game events with group loot, a boss without a corpse ID and a mixed-ID fixture.
do
 local W=E.Walkthrough
 local event=W.frame
 local inside,inst=true,hall.instanceId
 IsInInstance=function() return inside,"party" end
 GetInstanceInfo=function() return nil,nil,nil,nil,nil,nil,nil,inst end
 C_Map={GetBestMapForUnit=function() return nil end}
 InCombatLockdown=function() return true end
 W:Check()
 assert(event.events.ENCOUNTER_END and event.events.ENCOUNTER_LOOT_RECEIVED and event.events.LOOT_OPENED)
 assert(not event.events.COMBAT_LOG_EVENT_UNFILTERED)
 event:OnEvent("ENCOUNTER_END",3495,"localized",1,5,0)
 assert(not W:IsKilled(hall,2))
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",3495,987654,"link",1,"party-member")
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",3495,987654,"link",1,"other-member")
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",3495,987653,"link",0)
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",444444,987652,"link",1)
 assert(AetherGuideCharDB.dungeonEncounterLoot[hall.id][3495][987654])
 assert(not AetherGuideCharDB.dungeonEncounterLoot[hall.id][3495][987653])
 assert(not AetherGuideCharDB.dungeonEncounterLoot[hall.id][444444])
 local rows={};E.DungeonLoot:AddRows(rows,hall);assert(rows[2].text:match("4 items, 1 seen"))
 E.Adaptive.Open=noop;rows[2].onClick();rows={};E.DungeonLoot:AddRows(rows,hall)
 local expected="Seen in this encounter: "..E:ItemName(987654)
 local found=false;for _,row in ipairs(rows) do if row.text==expected then found=true end end;assert(found)
 local listed=E.DungeonLootReference[hall.instanceId][261316]
 E.DungeonLoot:CaptureEncounter(hall,3495,listed[1],1)
 local obs=AetherGuideCharDB.dungeonLootSources;obs[hall.id]={[261316]={[listed[1]]=true}}
 rows={};E.DungeonLoot:AddRows(rows,hall);assert(rows[2].text:match("4 items, 2 seen"))
 local corpse=0
 for _,row in ipairs(rows) do if row.text=="Seen on the boss: "..E:ItemName(listed[1]) then corpse=corpse+1 end end
 assert(corpse==1)
 local dal=W:FindFor(2959)
 inst=2959
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",3312,987649,"link",1)
 assert(AetherGuideCharDB.dungeonEncounterLoot[dal.id][3312][987649])
 local gnom=W:FindFor(90)
 inst=90
 local i=assert(W:BossForEncounter(gnom,2925))
 assert(gnom.bosses[i].name=="Grubbis")
 event:OnEvent("ENCOUNTER_END",2925,"localized",1,5,1)
 assert(W:IsKilled(gnom,i))
 assert(not W:BossDown(gnom,2925,"any",999999))
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",2925,987651,"link",2)
 assert(AetherGuideCharDB.dungeonEncounterLoot[gnom.id][2768][987651])
 event:OnEvent("ENCOUNTER_LOOT_RECEIVED",3495,987650,"link",1)
 inside=false;event:OnEvent("ENCOUNTER_LOOT_RECEIVED",3495,987650,"link",1)
 assert(not AetherGuideCharDB.dungeonEncounterLoot[hall.id][3495][987650])
 AetherGuideCharDB.walkthroughReturn=nil;W:Check()
 assert(not event.events.ENCOUNTER_LOOT_RECEIVED and not event.events.LOOT_OPENED)
 InCombatLockdown=nil
 local sample={id="numeric-priority",bosses={{name="Ambiguous"},{name="Second",encounterId=55,npcId=6}}}
 assert(W:BossDown(sample,55,"Ambiguous",nil)==2)
 print("Kill and group-loot event dispatch, unsupported events, identity conflicts and instance scoping passed")
end

-- The real SelectGuide API is allowed to load a previously inactive pack.
do
 local W=E.Walkthrough
 local target={id="delayed",title="Original route",steps={{action="TRAVEL"},{action="TRAVEL"}}}
 local loaded,available=false,false
 local active=hall
 E.GetGuide=function(_,id) if loaded and id==target.id then return target end end
 E.EnsureGuideLoaded=function(_,id) assert(id==target.id);loaded=available end
 E.GetActiveGuide=function() return active end
 E.GetActiveStep=function() return nil end
 E.ReconcileRouteLayout=noop;E.FindApplicableStep=function(_,_,idx) return idx end
 E.RefreshPassedPoint=noop;E.SetWaypoint=noop;E.FireEvent=noop;E.EvaluateProgress=noop
 AetherGuideCharDB.guideProgress[target.id]=2
 AetherGuideCharDB.walkthroughReturn={guideId=target.id,walkthrough=hall.id}
 assert(not W:Return() and AetherGuideCharDB.walkthroughReturn)
 available=true;W.frame:OnEvent("PLAYER_REGEN_ENABLED")
 assert(AetherGuideCharDB.activeGuideId==target.id and AetherGuideCharDB.stepIndex==2 and not AetherGuideCharDB.walkthroughReturn)
 AetherGuideCharDB.walkthroughReturn={guideId=target.id,walkthrough=hall.id};active={id="chosen"}
 assert(not W:Return() and not AetherGuideCharDB.walkthroughReturn)
 print("Deferred pack loading, return to saved step and manual route selection passed")
end
