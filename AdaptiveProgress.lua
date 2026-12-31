-- DEV7 adaptive, read-only progression. No crafting, movement or quest interaction is automated here.
local E=AetherGuide
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)
local L=E.L or setmetatable({},{__index=function(_,k) return k end})
local A={}; E.Adaptive=A
local packs={AetherGuide_DungeonsAndClasses=true,AetherGuide_Professions=true,AetherGuide_ForeverExtras=true,AetherGuide_Battlegrounds=true,AetherGuide_Explorer=true,AetherGuide_Treasure=true,AetherGuide_Gold=true,AetherGuide_MountsPets=true,AetherGuide_WorldEvents=true}
local actions={LEARN_PROFESSION=true,TRAIN_RANK=true,SKILL_TARGET=true,GATHER_LOOP=true,GATHER=true,CRAFT=true,LEARN_RECIPE=true,EVENT_WAIT=true,HANDIN=true}
local professions={'Mining','Herbalism','Skinning','First Aid','Cooking','Fishing','Alchemy','Blacksmithing','Enchanting','Engineering','Leatherworking','Tailoring'}
function E:IsAdaptivePack(name) return packs[name]==true end
function E:LoadAdaptivePack(name)
 if not packs[name] then return false,L["Unknown pack"] end
 if not (C_AddOns and C_AddOns.LoadAddOn) then return false,L["Add-on API unavailable"] end
 if C_AddOns.GetAddOnMetadata then local min=tonumber(C_AddOns.GetAddOnMetadata(name,'X-AetherGuide-MinEngine'));if min and min>(E.ENGINE_VERSION or 0) then return false,L["Incompatible engine version"] end end
 if C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) then return true end
 if InCombatLockdown and InCombatLockdown() then return false,L["Try outside combat"] end
 local ok,v,why=pcall(C_AddOns.LoadAddOn,name)
 return ok and v and true or false,why or (not ok and v)
end
local function bag(id)
 local get=C_Item and C_Item.GetItemCount or GetItemCount
 if not (get and id) then return nil end
 local ok,n=pcall(get,id,false);return ok and type(n)=='number' and n or nil
end
local function on(q) return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q)==true end
local function flagged(q) return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q)==true end
local function state()
 if not AetherGuideCharDB then return {} end
 AetherGuideCharDB.adaptive=AetherGuideCharDB.adaptive or {};return AetherGuideCharDB.adaptive
end
function A:IsAction(a) return actions[a]==true end
function A:Skill(name)
 if not E.Branches then return nil,nil end
 return E.Branches:GetProfessionSkill(name),E.Branches:GetProfessionCap(name)
end
-- Repeatable turn-ins need a new event, not a previous lap's quest flag. Keep
-- a transient receipt keyed by actual focused step; never infer from missing items.
local receipts={}
function A:ClearReceipts(id) receipts[id]=nil end
function A:RecordHandin(q)
 local s,i,g=E:GetActiveStep()
 if g and s and s.action=='HANDIN' and s.questId==q then
  receipts[g.id]=receipts[g.id] or {};receipts[g.id][i]=true
 end
end
function A:Complete(s,g,i)
 local a=s.action
 if a=='LEARN_PROFESSION' then local rank=self:Skill(s.skillName);return rank~=nil and rank>0 end
 if a=='TRAIN_RANK' then local _,cap=self:Skill(s.skillName);return cap~=nil and cap>=s.skillCap end
 if a=='SKILL_TARGET' or a=='GATHER_LOOP' then local rank=self:Skill(s.skillName);return rank~=nil and rank>=s.skillTarget end
 if a=='GATHER' or a=='CRAFT' then local n=bag(s.itemId);return n~=nil and n>=(s.count or 1) end
 if a=='HANDIN' then
  if s.oneTime and flagged(s.questId) and not on(s.questId) then return true end
  return g~=nil and receipts[g.id]~=nil and receipts[g.id][i]==true and not on(s.questId)
 end
 if a=='LEARN_RECIPE' and s.recipeId then return self:KnowsRecipe(s.recipeId) end
 if a=='EVENT_WAIT' then for _,q in ipairs(s.eventQuests or {}) do if on(q) then return true end end end
 -- Unknown recipe or event state requires explicit manual confirmation.
 return false
end
function A:MaybeLoop(s,g,i)
 if not (s and s.action=='GATHER_LOOP' and s.loopStart and s.loopStart<i and E:IsStepApplicable(s) and not E:IsStepSkipped(g.id,i)) then return false end
 local rank,cap=self:Skill(s.skillName)
 if not rank or rank>=s.skillTarget or (cap and rank>=cap) then return false end
 local dist=E:GetDistanceToStep(s)
 if not dist or dist>(s.radius or 25) then return false end
 -- Never re-enter the evaluator synchronously: explicit step focus prevents recursive evaluation.
 return E:SelectGuide(g.id,s.loopStart)==true
end
function A:RepeatStage()
 local s,i,g=E:GetActiveStep()
 if not(s and g and s.loopStart and s.loopStart<i) then return false end
 return E:SelectGuide(g.id,s.loopStart)
end
local function fits(g)
 local f=UnitFactionGroup and UnitFactionGroup('player')
 return not f or g.faction=='Both' or g.faction==f
end
-- Rebuild indexes only after registration changes. Bag counts are queried only
-- when a player explicitly opens the activity list (no per-frame bag scans).
local index,rev
function A:Index()
 if rev==E.registryRevision and index then return index end
 index={handins={},classes={},professions={},dungeons={}};rev=E.registryRevision
 for _,g in pairs(E:GetAllGuides()) do
  if g.pack=='forever_extras' then
   for i,s in ipairs(g.steps) do
    if s.action=='HANDIN' or (s.action=='ACCEPT' and s.itemId) then index.handins[#index.handins+1]={g=g,s=s,i=i} end
   end
  elseif g.kind=='class' then index.classes[#index.classes+1]=g
  elseif g.pack=='professions' then index.professions[#index.professions+1]=g
  elseif g.kind=='walkthrough' then index.dungeons[#index.dungeons+1]=g end
 end
 table.sort(index.handins,function(a,b) if a.g.id==b.g.id then return a.i<b.i end;return a.g.id<b.g.id end)
 return index
end
function A:Activities()
 local out,counts={},{}
 for _,r in ipairs(self:Index().handins) do
  local s,g=r.s,r.g
  if fits(g) and E:IsStepApplicable(s) and (not s.minLevel or (UnitLevel and UnitLevel('player') or 0)>=s.minLevel) then
   if counts[s.itemId]==nil then counts[s.itemId]=bag(s.itemId) or false end
   local n=counts[s.itemId];local active=on(s.questId)
   if (active or (type(n)=='number' and n>=(s.count or 1))) and not (s.oneTime and flagged(s.questId) and not active) and not (s.action=='ACCEPT' and flagged(s.questId)) then
    local label=active and L["Quest active"] or L["In your bags. Check you can hand it in."]
    out[#out+1]={g=g,s=s,i=r.i,have=n,status=label}
   end
  end
 end
 return out
end
-- Class guide detours: the next class quest, and the next talent of your spec
-- when you have points to spend (TalentOrder.lua). No training detours: class
-- guides are talents and class quests only.
function A:ClassTasks()
 local out={};local level=UnitLevel and UnitLevel('player') or 1
 local TO=E.TalentOrder;local talentShown=false
 local unspent=E.Talents and E.Talents:Unspent() or 0
 for _,g in ipairs(self:Index().classes) do if fits(g) and (not g.class or (UnitClass and g.class==select(2,UnitClass('player')))) then
  local gate=1;local found=false
  for i,s in ipairs(g.steps) do
   if s.action=='GRIND' then gate=s.level or gate end
   if gate<=level and E:IsStepApplicable(s) and not E:IsStepSkipped(g.id,i) then
    if s.questId and not E:IsQuestDone(s.questId) and (s.action=='ACCEPT' or on(s.questId)) and (not s.minLevel or s.minLevel<=level) and (s.action~='ACCEPT' or E:QuestAvailability(s,g)=='ok') and not found then out[#out+1]={g=g,s=s,i=i};found=true end
   end
  end
  if not talentShown and unspent>0 and TO and g.talentBuilds then local t=TO:NextText();if t then out[#out+1]={g=g,talent=t};talentShown=true end end
 end end
 return out
end
function A:Interrupt(g,i)
 local active,idx=E:GetActiveGuide(),select(2,E:GetActiveStep())
 if active and active.id~=g.id and not state().returnTo then state().returnTo={id=active.id,index=idx} end
 -- Hand-in can be selected again for another copy; only a new event completes it.
 if receipts[g.id] then receipts[g.id][i]=nil end
 return E:SelectGuide(g.id,i)
end
function A:Return()
 if E.ClassProgression and E.ClassProgression:Trip() then return E.ClassProgression:Return() end
 local r=state().returnTo;if not r then return false end
 if E:SelectGuide(r.id,r.index) then state().returnTo=nil;return true end
 return false
end
function A:ResetDungeon()
 local g=E:GetActiveGuide();if not(g and g.kind=='walkthrough' and E.Walkthrough) then return false end
 local db=AetherGuideCharDB;if db and db.walkthroughRuns then db.walkthroughRuns[g.id]=nil end
 if E.Repeatable then E.Repeatable:Reset(g) end
 return E:SelectGuide(g.id,1)
end
-- Material planning uses explicit player-entered per-craft quantities, not guessed recipes.
function A:MaterialPlan(crafts,items)
 local out={};if type(crafts)~='number' or crafts<1 or crafts%1~=0 or crafts>10000 or type(items)~='table' then return out end
 local totals={};for _,v in ipairs(items) do if type(v.id)=='number' and v.id>0 and v.id%1==0 and type(v.count)=='number' and v.count>0 and v.count%1==0 and v.count<=10000 then totals[v.id]=(totals[v.id] or 0)+v.count*crafts end end
 for id,n in pairs(totals) do local have=bag(id);out[#out+1]={itemId=id,need=n,have=have,missing=have and math.max(0,n-have) or nil} end
 table.sort(out,function(a,b)return a.itemId<b.itemId end);return out
end
local panel
local function say(s) if print then AetherGuide.Out('AetherGuide: '..s) end end
local function load(name) local ok,why=E:LoadAdaptivePack(name);if not ok then if E.Recovery then E.Recovery:PackFailed(name,why) else say(tostring(why or L["Pack unavailable"])) end end;return ok end
local function row(rows,text,fn,tip) rows[#rows+1]={text=text,onClick=fn,tooltip=tip} end
-- bridge (optional, Concept A): { open = fn(key), close = fn() } so the rows' links can open
-- their pages somewhere else (inside Concept A's window); without it they use this panel.
function A:Rows(page, bridge)
 local function Open(key) if bridge and type(bridge.open)=='function' then return bridge.open(key) end;return A:Open(key) end
 local function Close() if bridge and type(bridge.close)=='function' then return bridge.close() end;if panel then panel:Hide() end end
 local function Pick(g,i) if i then A:Interrupt(g,i) else E:SelectGuide(g.id) end;Close() end
 local rows={};row(rows,L["‹ Activity center"],function() Open('home') end)
 if page=='home' then
  if E.GuideQuality then row(rows,L['Check this guide'],function() Open('guidecheck') end) end
  if E.GuideOptimization then row(rows,L['Route shape and quest hubs'],function() Open('routeopt') end) end
  if E.GuideEvidence then for _,v in ipairs({{'recipeplan','Skill-up planner'},{'lootnotes','Dungeon drops you\'ve seen'},{'eventhistory','Event times and hand-ins'}}) do local key,label=v[1],v[2];row(rows,L[label],function() Open(key) end) end end
  local g=E:GetActiveGuide();if g then row(rows,(L["Continue: %s"]):format(g.title),function() Close() end) end
  if state().returnTo then row(rows,L["Return to previous guide"],function() A:Return();Close() end) end
  for _,v in ipairs({{'professions',L["Professions & materials"]},{'classes',L["Class progression"]},{'dungeons',L["Dungeon walkthroughs"]},{'extras',L["Forever extras: crates, writs and books"]},{'raid',L["Raid readiness"]},{'diagnostics',L["Diagnostics"]}}) do local key,title=v[1],v[2];row(rows,title,function() Open(key) end) end
  if E.Workshop then row(rows,L["Profession workshop"],function() Open('workshop') end) end
  row(rows,L["Endgame dashboard"],function() Close();E.Endgame:Open() end)
  if E.Adventure then E.Adventure:HomeRows(rows,function(key) Open(key) end) end
  for _,fn in ipairs(E.ActivityHomeRows or {}) do pcall(fn,rows,function(key) Open(key) end) end
 elseif E.GuideEvidence and (page=='recipeplan' or page=='lootnotes' or page=='eventhistory') then
  for _,v in ipairs(E.GuideEvidence:Rows(page)) do rows[#rows+1]=v end
 elseif page=='routeopt' and E.GuideOptimization then
  local _,i,g=E:GetActiveStep();g=g or E:GetActiveGuide();local anchor=g and AetherGuideCharDB and AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress[g.id] or i;for _,v in ipairs(E.GuideOptimization:Rows(g,anchor)) do rows[#rows+1]=v end
 elseif page=='guidecheck' and E.GuideQuality then
  local _,i,g=E:GetActiveStep();g=g or E:GetActiveGuide();for _,v in ipairs(E.GuideQuality:Rows(g,i)) do rows[#rows+1]=v end
 elseif E.Workshop and E.Workshop:IsPage(page) then
  E.Workshop:Rows(page,rows,function(key) Open(key) end)
 elseif E.Adventure and E.Adventure:IsPage(page) then
  E.Adventure:Rows(page,rows,function(key) Open(key) end,function(g,i) Pick(g,i) end)
 elseif E.ActivityPages and E.ActivityPages[page:match('^[^:]+') or page] then
  E.ActivityPages[page:match('^[^:]+') or page](page,rows,function(key) Open(key) end)
 elseif page=='professions' then
  if not load('AetherGuide_Professions') then return rows end
  for _,name in ipairs(professions) do local rank,cap=self:Skill(name);row(rows,('%s: %s / %s'):format(L[name],tostring(rank or '?'),tostring(cap or '?')),function() Open('skill:'..name) end) end
  row(rows,L["Material planner: /ag materials 5 2589:2 2320:1"],nil,L["Example: 5 crafts that each need 2 of item 2589 and 1 of item 2320. Use your own recipe's numbers."])
 elseif page:sub(1,6)=='skill:' then
  local name=page:sub(7);local rank,cap=self:Skill(name);row(rows,name..': '..tostring(rank or '?')..' / '..tostring(cap or '?'))
  for _,g in ipairs(self:Index().professions) do if fits(g) and (g.title:lower():find(name:lower(),1,true) or (name=='Mining' and g.id:find('_ore_',1,true)) or (name=='Herbalism' and g.id:find('_herb_',1,true))) then row(rows,g.title,function() Pick(g) end) end end
  row(rows,L["Recipes from your profession window"],function() Open('recipes') end)
  if E.Workshop then E.Workshop:SkillRows(name,rows,function(key) Open(key) end) end
  local R=E.ReferenceWorld;local mid,x,y;if R then mid,x,y=R:PlayerPoint() end
  local trainer=mid and R:Nearest(mid,x,y,'trainer',UnitFactionGroup and UnitFactionGroup('player'),name)
  if trainer then row(rows,(L["Nearest trainer: %s (%.1f, %.1f)"]):format(tostring(trainer[2]),trainer[5],trainer[6])) end
  row(rows,(L["Find a trainer: /ag world service trainer %s"]):format(name),nil,L["From the map data. Check the trainer is still there."])
  if load('AetherGuide_ForeverExtras') then
   for _,r in ipairs(self:Index().handins) do if fits(r.g) and r.s.skillName==name then local x=r;row(rows,x.s.note,function() Pick(x.g,x.i) end,L["From the Forever extras guide. Ingredients and skill-ups aren't checked."]) end end
  end
 elseif page=='classes' then
  if not load('AetherGuide_DungeonsAndClasses') then return rows end
  for _,r in ipairs(self:ClassTasks()) do local x=r;if x.talent then row(rows,(L["Talent points to spend (press N). %s"]):format(x.talent)) else row(rows,x.s.note or x.g.title,function() Pick(x.g,x.i) end) end end
  for _,g in ipairs(self:Index().classes) do if fits(g) and g.steps[1] and E:IsStepApplicable(g.steps[1]) then row(rows,g.title,function() Pick(g) end) end end
 elseif page=='dungeonroute' then
  local guide=E:GetActiveGuide()
  if guide and guide.kind=='walkthrough' then E.Walkthrough:RouteRows(rows,guide)
  else row(rows,L["Select a dungeon walkthrough first."]) end
 elseif page=='dungeons' then
  local active=E:GetActiveGuide()
  if active and active.kind=='walkthrough' then
   row(rows,L["Walkthrough landmarks"],function() Open('dungeonroute') end)
  end
  if E.DungeonCompanion then E.DungeonCompanion:MenuRows(rows,function(key) Open(key) end) end
  if not load('AetherGuide_DungeonsAndClasses') then return rows end
  for _,g in ipairs(self:Index().dungeons) do if fits(g) then local count=0;for i in ipairs(g.bosses or {}) do if E.Walkthrough and E.Walkthrough:IsKilled(g,i) then count=count+1 end end;row(rows,(L["%s — bosses %d/%d"]):format(g.title,count,#(g.bosses or {})),function() Pick(g) end) end end
  row(rows,L["Reset current dungeon tracking: /ag resetdungeon"],nil,L["Use after the dungeon resets. This only clears the add-on's list of bosses killed."])
 elseif page=='extras' then
  if not load('AetherGuide_ForeverExtras') then return rows end
  for _,r in ipairs(self:Activities()) do local x=r;row(rows,x.status..' — '..(x.s.note or x.g.title),function() Pick(x.g,x.i) end,L["Having the item doesn't always mean you can hand it in."]) end
  row(rows,L["All Forever guides"]);for _,g in ipairs(E:GetOrderedGuides()) do if g.pack=='forever_extras' and fits(g) then row(rows,g.title,function() Pick(g) end) end end
 elseif page=='raid' then
  if not E:LoadEndgame() then return rows end
  for _,r in ipairs(E.Endgame:Readiness()) do local x=r;row(rows,(L["%s: %d of %d steps done"]):format(x.guide.title,x.done,x.total),function() Pick(x.guide) end,L["Counts only what the add-on can see. Check the raid's own requirements too."]);for _,m in ipairs(x.materials) do row(rows,(L["  %s: %s of %d"]):format(E:ItemName(m.itemId),tostring(m.have or '?'),m.need)) end;if x.reputation~=nil then row(rows,(L["  Reputation remaining: %s"]):format(tostring(x.reputation))) end end
  row(rows,L["Gear, role and reputation details"],function() Close();E.Endgame:Open() end)
 elseif page=='recipes' then
  for _,r in ipairs(self:RecipeRows()) do rows[#rows+1]=r end
 elseif page=='diagnostics' then
  local n,steps=0,0;for _,g in pairs(E:GetAllGuides()) do n=n+1;steps=steps+#g.steps end
  row(rows,(L["Loaded guides: %d · steps: %d"]):format(n,steps));row(rows,(L["Guide list version: %s"]):format(tostring(E.registryRevision)))
  if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then UpdateAddOnMemoryUsage();row(rows,(L["Memory: %.1f KB"]):format(GetAddOnMemoryUsage('AetherGuide') or 0)) end
  row(rows,L["Full bug report: /ag bug"]);row(rows,L["The terrain arrow and travel lines are best guesses, not checked safe paths."])
 end
 return rows
end
function A:IsJourneyVisible()
 return panel and panel.page=="journey" and panel:IsShown()
end
function A:Open(page)
 -- While a row of Concept A's inside page runs, the page it opens goes there (ConceptA.lua).
 if type(self.redirect)=='function' and self.redirect(page or 'home') then return end
 if not E.Panels then return end
 if not panel then panel=E.Panels:Create({name='AetherGuideActivityPanel',key='activities',title=L["AetherGuide: Activity center"],width=560,height=420});panel.list=E.Panels:List(panel,18,19);panel.list:SetPoint('TOPLEFT',12,-38);panel.list:SetPoint('BOTTOMRIGHT',-12,12) end
 panel.page=page or 'home'
 panel.list:SetItems(self:Rows(panel.page));panel:Show()
end
E:RegisterSlash('activities',function(rest) A:Open(rest~='' and rest or 'home') end,"activity center: professions, classes, dungeons, Forever extras, raid readiness")
E:RegisterSlash('professions',function() A:Open('professions') end,"your professions and their guides")
E:RegisterSlash('extras',function() A:Open('extras') end,"Forever crates, writs and books you can hand in")
E:RegisterSlash('classprogress',function() A:Open('classes') end,"class training, quests and talents for your level")
E:RegisterSlash('dungeonprogress',function() A:Open('dungeons') end,"dungeon walkthroughs and bosses killed")
E:RegisterSlash('returnactivity',function() if not A:Return() then say(L["No previous activity to return to."]) end end,"go back to the guide you were on before a side task")
E:RegisterSlash('repeatstage',function() if not A:RepeatStage() then say(L["No gathering stage selected."]) end end,"go back to the start of this gathering loop")
E:RegisterSlash('resetdungeon',function() if not A:ResetDungeon() then say(L["Select a dungeon walkthrough first."]) end end,"clear this dungeon's boss tracking (after a real reset)")
E:RegisterSlash('materials',function(rest) local crafts=tonumber(rest:match('^%s*(%d+)'));local items={};for id,n in rest:gmatch('(%d+):(%d+)') do items[#items+1]={id=tonumber(id),count=tonumber(n)} end;for _,m in ipairs(A:MaterialPlan(crafts,items)) do say((L["%s: need %d, have %s, missing %s"]):format(E:ItemName(m.itemId),m.need,tostring(m.have or '?'),tostring(m.missing or '?'))) end end,"material totals: /ag materials <crafts> <item id>:<count> ...")
E:RegisterNoteLine('adaptive',function(s,g,i)
 if not(s and A:IsAction(s.action)) then return end
 if s.action=='HANDIN' then return L["Hand this in yourself. The step ticks off when the hand-in goes through."] end
 if s.skillName then local r,c=A:Skill(s.skillName);return ('%s: %s/%s%s'):format(s.skillName,tostring(r or '?'),tostring(c or '?'),s.skillTarget and (L[" · target %d"]):format(s.skillTarget) or s.skillCap and (L[" · cap target %d"]):format(s.skillCap) or '')..(s.loopStart and L[" · /ag repeatstage"] or '') end
 if s.action=='EVENT_WAIT' then return L["Wait for the event to start, then go on."] end
end,13)
local function call(fn,...) if type(fn)~='function' then return nil end local ok,a,b,c,d=pcall(fn,...) if ok then return a,b,c,d end end
local function foreignProfession()
 local t = C_TradeSkillUI or {}
 return call(t.IsTradeSkillLinked) or call(t.IsTradeSkillGuild) or call(t.IsNPCCrafting)
     or call(IsTradeSkillLinked) or call(IsTradeSkillGuild)
end

-- The older enchanting window uses CraftFrame; other professions use TradeSkillFrame.
local function visible(frame)
 return not frame or not frame.IsShown or frame:IsShown()
end

local function legacyPane()
 local count = call(GetNumTradeSkills)
 if type(count) == "number" and count > 0 and GetTradeSkillInfo and visible(TradeSkillFrame) then
  return math.min(count,5000), GetTradeSkillRecipeLink, GetTradeSkillInfo, false,
      GetTradeSkillNumReagents, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink
 end
 count = call(GetNumCrafts)
 if type(count) == "number" and count > 0 and GetCraftInfo and visible(CraftFrame) then
  return math.min(count,5000), GetCraftRecipeLink, GetCraftInfo, true,
      GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink
 end
end

local function recipeRow(index, linkFn, infoFn, craftFrame)
 local name, second, third = call(infoFn,index)
 local difficulty = second
 if craftFrame then difficulty = third end
 if not name or difficulty == "header" or difficulty == "subheader" then return end
 local link = call(linkFn,index)
 local id
 if type(link) == "string" then
  id = tonumber(link:match("|Henchant:(%d+)") or link:match("|Hspell:(%d+)"))
 end
 return name, difficulty, id
end

local recipeIndex
function A:KnowsRecipe(id)
 if call(IsPlayerSpell,id) == true or call(IsSpellKnown,id) == true then return true end
 if foreignProfession() then return false end
 local info = call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo,id)
 if type(info) == "table" and type(info.learned) == "boolean" then return info.learned end
 local count, linkFn, infoFn, craft = legacyPane()
 if not count or not linkFn then return false end
 if not recipeIndex or recipeIndex.count ~= count or recipeIndex.fn ~= infoFn then
  recipeIndex = {count=count, fn=infoFn, known={}}
  for i=1,count do
   local _, _, spell = recipeRow(i,linkFn,infoFn,craft)
   if spell then recipeIndex.known[spell] = true end
  end
 end
 return recipeIndex.known[id] == true
end

local recipeEvents = AetherGuide:EventFrame("AdaptiveProgress")
for _, event in ipairs({"TRADE_SKILL_SHOW","TRADE_SKILL_UPDATE","TRADE_SKILL_LIST_UPDATE","TRADE_SKILL_CLOSE",
                        "CRAFT_SHOW","CRAFT_UPDATE","CRAFT_CLOSE","SKILL_LINES_CHANGED","SPELLS_CHANGED","NEW_RECIPE_LEARNED"}) do
 AetherGuide.SafeRegister(recipeEvents, event)
end
recipeEvents:SetScript("OnEvent",function() recipeIndex = nil end)

function A:CaptureRecipes()
 self.recipes = {}
 self.recipeProfession = nil
 if foreignProfession() then return self.recipes,L["Open your own profession window."] end
 local count, linkFn, infoFn, craft, reagentCount, reagentInfo, reagentLink = legacyPane()
 if not count or not reagentCount or not reagentInfo or not reagentLink then return self:CaptureRecipesModern() end
 local out = self.recipes
 if craft then self.recipeProfession = call(GetCraftSkillLine) or call(GetCraftDisplaySkillLine)
 else self.recipeProfession = call(GetTradeSkillLine) end
 for i=1,count do
  local name, difficulty, id = recipeRow(i,linkFn,infoFn,craft)
  if name then
   local n = call(reagentCount,i)
   if type(n) == "number" and n > 0 and n <= 100 and n % 1 == 0 then
    local items = {}
    for j=1,n do
     local _, _, need = call(reagentInfo,i,j)
     local link = call(reagentLink,i,j)
     local item = type(link) == "string" and tonumber(link:match("item:(%d+)"))
     if not item or type(need) ~= "number" or need < 1 or need % 1 ~= 0 then break end
     items[#items+1] = {id=item,count=need}
    end
    if #items == n then
     local product, quantity
     if not craft then
      local link = call(GetTradeSkillItemLink, i)
      product = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
      local low, high = call(GetTradeSkillNumMade, i)
      if low == high then quantity = low end
     end
     out[#out+1] = {name=name,difficulty=difficulty,items=items,index=i,recipeID=id,productID=product,outputPerCraft=quantity}
    end
   end
  end
 end
 return out,#out==0 and L["No recipes yet. Keep the profession window open a moment while it loads."] or nil
end
-- The profession window on clients with C_TradeSkillUI (WoW: Forever): the
-- same recipe list from recipe IDs. Uses the schematic API where it exists and
-- the older per-reagent calls otherwise; recipes whose reagents haven't loaded
-- are left out, as above.
local DIFFICULTY={[0]='optimal',[1]='medium',[2]='easy',[3]='trivial'}
function A:CaptureRecipesModern()
 local T=C_TradeSkillUI
 if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return {},L["Open a profession window first"] end
 local base=call(T.GetBaseProfessionInfo)
 if type(base)=="table" and type(base.professionName)=="string" then self.recipeProfession=base.professionName end
 local ids=call(T.GetAllRecipeIDs)
 if type(ids)~='table' or #ids==0 then return {},L["Open a profession window first"] end
 local out={}
 for n,id in ipairs(ids) do
  if n>5000 then break end
  local info=call(T.GetRecipeInfo,id)
  if type(info)=='table' and info.name and info.learned==true and info.type~='header' and info.type~='subheader' then
   local items,valid={},true
   local sch=call(T.GetRecipeSchematic,id,false)
   if type(sch)=='table' and type(sch.reagentSlotSchematics)=='table' then
    for _,slot in ipairs(sch.reagentSlotSchematics) do
     local need=slot.quantityRequired;local r=slot.reagents and slot.reagents[1];local itemID=r and r.itemID
     if slot.required~=false then
      if slot.reagentType~=nil and slot.reagentType~=1 then valid=false;break end
      if type(need)~='number' or need<1 or not itemID or #slot.reagents~=1 then valid=false;break end
      items[#items+1]={id=itemID,count=need}
     end
    end
   elseif T.GetRecipeNumReagents then
    local k=call(T.GetRecipeNumReagents,id)
    if type(k)~='number' or k<1 or k>100 or k%1~=0 then valid=false else
     for j=1,k do
      local _,_,need=call(T.GetRecipeReagentInfo,id,j);local link=call(T.GetRecipeReagentItemLink,id,j)
      local itemID=type(link)=='string' and tonumber(link:match('item:(%d+)'))
      if type(need)~='number' or need<1 or not itemID then valid=false;break end
      items[#items+1]={id=itemID,count=need}
     end
    end
   else valid=false end
   if valid and #items>0 then
    local d=info.difficulty;if type(d)~='string' then d=DIFFICULTY[info.relativeDifficulty] end
    local link = call(T.GetRecipeItemLink, id)
    local product = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    local quantity
    if type(sch) == "table" and sch.quantityMin == sch.quantityMax then quantity = sch.quantityMin end
    out[#out+1]={name=info.name,difficulty=d,items=items,index=id,recipeID=id,productID=product,outputPerCraft=quantity}
   end
  end
 end
 self.recipes=out;return out,#out==0 and L["No recipes yet. Keep the profession window open a moment while it loads."] or nil
end
function A:RecipeCapacity(recipe)
 local cap
 for _,m in ipairs(self:MaterialPlan(1,recipe.items)) do if m.have==nil then return nil end;local n=math.floor(m.have/m.need);cap=cap and math.min(cap,n) or n end
 return cap
end
function A:RecipeRows()
 local recipes,why=self:CaptureRecipes();local rows={};if why then row(rows,why) end
 for _,r in ipairs(recipes) do local x=r;local cap=self:RecipeCapacity(x);row(rows,(L['%s (%s) · your bags can make %s']):format(x.name,L[({optimal='orange',medium='yellow',easy='green',trivial='grey'})[x.difficulty] or tostring(x.difficulty or '?')],tostring(cap or '?')),function()
  for _,m in ipairs(A:MaterialPlan(1,x.items)) do say((L["%s: %s, need %d, have %s"]):format(x.name,E:ItemName(m.itemId),m.need,tostring(m.have or '?'))) end
 end,L["Click to see what one craft needs and how many you have."]) end
 return rows
end
E:RegisterSlash('recipes',function() A:Open('recipes') end,"recipes and materials from your open profession window")
