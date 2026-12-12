-- User-controlled observations. No automatic crafting, loot or collection action.
local E=AetherGuide;local Q=E.GuideQuality;local L=E.L
local B={};E.GuideEvidence=B
local function positive(v)return type(v)=='number' and v==v and v>0 and v<2147483648 and v%1==0 end
local function nonnegative(v)return type(v)=='number' and v==v and v>=0 and v<1e12 end
local function call(fn,...)if type(fn)~='function' then return end;local ok,a,b,c,d=pcall(fn,...);if ok then return E.Plain(a),E.Plain(b),E.Plain(c),E.Plain(d) end end
local function state()local d=AetherGuideCharDB;if type(d)~="table" then return end;d.evidence=type(d.evidence)=='table' and d.evidence or {};return d.evidence end
local function now()return call(GetServerTime) or 0 end
local function build()local _,v=call(GetBuildInfo);return tostring(v or 'unknown')end
local function row(rows,t,fn,tip)rows[#rows+1]={text=t,onClick=fn,tooltip=tip}end
function B:ObserveRecipes(profession,recipes)
 local d=state();if not d or type(profession)~='string' or #profession>100 or type(recipes)~='table' then return 0 end
 local allowed={Alchemy=true,Blacksmithing=true,Enchanting=true,Engineering=true,Leatherworking=true,Tailoring=true,Cooking=true,['First Aid']=true,Mining=true,Herbalism=true,Skinning=true,Fishing=true}
 if not allowed[profession] then return 0 end
 local rank,cap=E.Adaptive:Skill(profession);if not positive(rank) then return 0 end
 local current = recipes == E.Adaptive.recipes and E.Adaptive.recipeProfession
 if not current then
  local info = call(C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo)
  current = type(info) == "table" and info.professionName or call(GetTradeSkillLine)
 end
 if type(current)=='string' and current~='' and current~=profession and current~=L[profession] then return 0 end
 local labelSource=type(current)=='string' and current~='' and 'client profession name' or 'player-supplied profession label'
 d.recipes=type(d.recipes)=='table' and d.recipes or {};local n=0;local count=0;for _ in pairs(d.recipes) do count=count+1 end
 for _,r in ipairs(recipes) do
  -- Save only stable recipe spell IDs from the profession API or a recipe link.
  if positive(r.recipeID) and type(r.name)=='string' and #r.name<=200 and type(r.items)=='table' and #r.items>0 and #r.items<=100 then
   local items,valid={},true;for _,v in ipairs(r.items) do if not positive(v.id) or not positive(v.count) or v.count>10000 then valid=false;break end;items[#items+1]={id=v.id,count=v.count} end
   local k=profession..':'..r.recipeID;if valid and (count<1500 or d.recipes[k]) then
    if not d.recipes[k] then count=count+1 end
    d.recipes[k]={id=r.recipeID,name=r.name,profession=profession,items=items,difficulty=r.difficulty,rank=rank,cap=cap,build=build(),observed=now(),professionEvidence=labelSource};n=n+1
   end
  end
 end;return n
end
function B:SetPrice(id,copper)
 local d=state();if not d or not positive(id) or not nonnegative(copper) or copper%1~=0 then return false end
 d.prices=type(d.prices)=='table' and d.prices or {};local count=0;for _ in pairs(d.prices) do count=count+1 end;if count>=1500 and not d.prices[id] then return false end
 d.prices[id]={copper=copper,time=now()};return true
end
function B:RecipeCost(recipe)
 local d=state();local cost=0;local current=now();local prices=d and type(d.prices)=="table" and d.prices or {};if type(recipe.items)~='table' or #recipe.items==0 then return nil end
 for _,v in ipairs(recipe.items) do local p=prices[v.id];if type(p)~="table" or not nonnegative(p.copper) or not positive(v.count) or not nonnegative(p.time) or p.time<=0 or current<p.time or current-p.time>7*86400 then return nil end;cost=cost+p.copper*v.count end;return cost
end
local COLOUR={optimal='orange',orange='orange',medium='yellow',yellow='yellow',easy='green',green='green',trivial='grey',gray='grey',grey='grey'}
local difficulties={optimal=1,orange=1,medium=2,yellow=2,easy=3,green=3,trivial=4,gray=4,grey=4}
function B:RankRecipes(recipes)
 local out={};for _,r in ipairs(recipes or {}) do local d=difficulties[tostring(r.difficulty):lower()];if d and d<4 and #out<5000 then local cap=E.Adaptive:RecipeCapacity(r);out[#out+1]={recipe=r,priority=d,capacity=cap,cost=self:RecipeCost(r)} end end
 table.sort(out,function(a,b)if a.priority~=b.priority then return a.priority<b.priority end;if ((a.capacity or 0)>0)~=((b.capacity or 0)>0) then return (a.capacity or 0)>0 end;if (a.cost==nil)~=(b.cost==nil) then return a.cost~=nil end;if a.cost and b.cost and a.cost~=b.cost then return a.cost<b.cost end;return tostring(a.recipe.name)<tostring(b.recipe.name) end);return out
end
-- Plan a single attempt at the observed rank. Re-read recipe colour and rank
-- after each attempt; no unverified skill-up probability or threshold.
function B:NextCraft(profession, target, recipes)
 local rank,cap=E.Adaptive:Skill(profession)
 if not positive(rank) or not positive(cap) or rank>cap or not positive(target) then return nil,"unknown skill or target" end
 if rank>=target then return nil,"target reached" end
 if rank>=cap then return nil,"training cap reached" end
 local ranked=self:RankRecipes(recipes)
 for _,row in ipairs(ranked) do
  local r=row.recipe
  if positive(r.recipeID) and type(r.items)=="table" and #r.items>0 then
   local totals,valid={},true
   for _,v in ipairs(r.items) do if not positive(v.id) or not positive(v.count) then valid=false;break end;totals[v.id]=(totals[v.id] or 0)+v.count end
   if valid then return {recipe=r,rank=rank,cap=cap,target=math.min(target,cap),materials=totals,cost=row.cost,capacity=row.capacity,recheck=true} end
  end
 end
 return nil,"no eligible learned recipe"
end
E:RegisterSlash("professionsequence",function(rest)
 local profession,target=(rest or ""):match("^%s*(.-)%s+(%d+)%s*$")
 if not profession then AetherGuide.Out("/ag professionsequence <profession> <target skill>");return end
 local recipes=E.Adaptive:CaptureRecipes()
 local current=E.Adaptive.recipeProfession
 if type(current)~="string" or (current~=profession and current~=L[profession]) then E:Print(L["open the matching profession window first."]);return end
 local plan,why=B:NextCraft(profession,tonumber(target),recipes)
 if not plan then AetherGuide.Out("AetherGuide: "..why);return end
 AetherGuide.Out(("AetherGuide: %s, rank %d/%d, one attempt; recheck after crafting. Cost: %s copper."):format(plan.recipe.name,plan.rank,plan.cap,tostring(plan.cost or "unknown")))
 for id,n in pairs(plan.materials) do AetherGuide.Out(("item %d x%d"):format(id,n)) end
end,"the next recipe to make toward a skill level",true)

-- Loot attribution requires an active authored walkthrough and an explicit
-- boss selection. Player observation only; no rate, availability or source claim.
function B:RecordLoot(g,boss,item)
 local d=state();if not d or not g or g.kind~='walkthrough' or not positive(boss) or not g.bosses or not g.bosses[boss] or not positive(item) then return false end
 d.loot=type(d.loot)=='table' and d.loot or {};local key=g.id..':'..boss..':'..item;local count=0;for _ in pairs(d.loot) do count=count+1 end
 if count>=1500 and not d.loot[key] then return false end
 local old=d.loot[key];local current=build();local n=type(old)=="table" and old.build==current and nonnegative(old.observations) and math.floor(old.observations) or 0
 d.loot[key]={guide=g.id,boss=boss,item=item,observations=math.min(10000,n+1),build=current,observed=now()};return true
end
function B:Loot(g)
 local d=state();local out={};for _,r in pairs(d and type(d.loot)=="table" and d.loot or {}) do if type(r)=="table" and r.guide==g.id and positive(r.item) and positive(r.boss) then out[#out+1]=r end end;table.sort(out,function(a,b)if a.boss~=b.boss then return a.boss<b.boss end;return a.item<b.item end);return out
end
-- Ownership can only be checked for an explicitly supplied journal ID. Unknown
-- data never marks any route complete; manual association is not a source map.
function B:Owned(kind,id)
 if not positive(id) then return nil end
 if kind=='mount' and C_MountJournal then local fn=C_MountJournal.GetMountInfoByID;if type(fn)~='function' then return nil end;local ok,owned=pcall(function()return E.Plain(select(11,fn(id)))end);if ok and type(owned)=='boolean' then return owned end
 elseif kind=='pet' and C_PetJournal then local n=call(C_PetJournal.GetNumCollectedInfo,id);if type(n)=='number' and n>=0 then return n>0 end end
 return nil
end
function B:EventReceipt(qid,g,i)
 if not positive(qid) or not g or g.pack~='world_events' then return false end;local d=state();if not d then return false end
 local s=g.steps[i];if not s or s.questId~=qid then return false end
 d.events=type(d.events)=='table' and d.events or {};d.events[#d.events+1]={guide=g.id,quest=qid,index=i,observed=now(),build=build()};while #d.events>300 do table.remove(d.events,1) end;return true
end
function B:CalendarDetails()
 local C=C_Calendar;local d=call((C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) or (C and C.GetDate));if type(d)~='table' or not positive(d.monthDay) then return {} end
 local n=call(C and C.GetNumDayEvents,0,d.monthDay);if type(n)~='number' or n<0 then return {} end;local out={}
 local function stamp(t)if type(t)~='table' or not (positive(t.year) and positive(t.month) and positive(t.monthDay) and nonnegative(t.hour) and nonnegative(t.minute)) or t.month>12 or t.monthDay>31 or t.hour>23 or t.minute>59 then return nil end;return ('%04d-%02d-%02d %02d:%02d'):format(t.year,t.month,t.monthDay,t.hour,t.minute)end
 for i=1,math.min(n,100) do local e=call(C.GetDayEvent,0,d.monthDay,i);if type(e)=='table' and type(e.title)=='string' then out[#out+1]={title=e.title,start=stamp(e.startTime),finish=stamp(e.endTime)} end end;return out
end
function B:Rows(page)
 local rows={};local d=state();if page=='recipeplan' then
  local recipes,why=E.Adaptive:CaptureRecipes();if why then row(rows,why) end
  row(rows,L['Recipes you know that still give skill, best first: by colour, what your bags can make, and the prices you\'ve entered. Skill-ups aren\'t guaranteed.'])
  for i,r in ipairs(self:RankRecipes(recipes)) do if i>50 then break end;row(rows,(L['%s · %s · can make %s · %s copper each']):format(r.recipe.name,L[COLOUR[tostring(r.recipe.difficulty):lower()] or tostring(r.recipe.difficulty)],tostring(r.capacity or '?'),tostring(r.cost or '?')),nil,L['Only recipes you\'ve learned.']) end
  row(rows,L['Save your recipes: open the profession window, then /ag saverecipes Alchemy (your profession\'s name)']);row(rows,L['Set a material\'s price: /ag materialprice <item id> <copper each>'])
 elseif page=='lootnotes' then local g=E:GetActiveGuide();if not g or g.kind~='walkthrough' then row(rows,L['Select a dungeon walkthrough first.']) else
  row(rows,g.title)
  if E.DungeonLoot then E.DungeonLoot:AddRows(rows,g) end
  for _,v in ipairs(self:Loot(g)) do local name=g.bosses[v.boss];if type(name)=='table' then name=name.name end;local c=E.Gear and call(E.Gear.Compare,E.Gear,v.item,E.Endgame and E.Endgame:Role());row(rows,(L['%s: %s · seen %d times%s']):format(tostring(name or v.boss),E:ItemName(v.item),v.observations,c and (' · +%.0f%%'):format(c.gain*100) or '')..(v.revalidate and (' · '..L['seen on an older game build: check again']) or ''),nil,L['Drops you recorded, not a drop rate.']) end
  row(rows,L['Record a drop you saw: /ag observedloot <boss number> <item id>']) end
 elseif page=='eventhistory' then for _,e in ipairs(self:CalendarDetails()) do row(rows,e.title..' · '..tostring(e.start or '?')..' – '..tostring(e.finish or '?'),nil,L['Times from the game\'s calendar. Check the event is on.']) end
  for i=#(d and d.events or {}),math.max(1,#(d and d.events or {})-49),-1 do local v=d.events[i];if v then row(rows,(L['Quest %d · %s · %s']):format(v.quest,(E:GetGuide(v.guide) or {}).title or v.guide,E.Dates and tonumber(v.observed) and E.Dates:DateTime(v.observed,true) or tostring(v.observed)),nil,L['You handed this in. The event may be over now.']) end end
 end;return rows
end
local function say(v)if print then AetherGuide.Out('AetherGuide: '..L[v])end end
E:RegisterSlash('recipeplan',function()E.Adaptive:Open('recipeplan')end,'plan skill-ups from the recipes you know')
E:RegisterSlash('saverecipes',function(rest)local n=B:ObserveRecipes(rest,E.Adaptive:CaptureRecipes());say((L['Saved %d recipes.']):format(n))end,'save the recipes you know for a profession')
E:RegisterSlash('materialprice',function(rest)local a,b=rest:match('^(%d+)%s+(%d+)$');say(B:SetPrice(tonumber(a),tonumber(b)) and 'Price saved.' or 'Usage: /ag materialprice <item id> <copper each>')end,'set a material\'s price')
E:RegisterSlash('lootnotes',function()E.Adaptive:Open('lootnotes')end,'drops you\'ve recorded in this dungeon')
E:RegisterSlash('observedloot',function(rest)local a,b=rest:match('^(%d+)%s+(%d+)$');say(B:RecordLoot(E:GetActiveGuide(),tonumber(a),tonumber(b)) and 'Drop recorded.' or 'Open a dungeon walkthrough first, then give a boss number and an item id.')end,'record a drop you saw from a boss')
E:RegisterSlash('collectioncheck',function(rest)local k,id=rest:match('^(%a+)%s+(%d+)$');local v=B:Owned(k,tonumber(id));say(v==nil and 'The game didn\'t say whether you have it. Use mount <id> or pet <species id>.' or v and 'You have it.' or 'You don\'t have it yet.')end,'check whether you have a mount or pet (mount <id> or pet <species id>)')
E:RegisterSlash('eventhistory',function()E.Adaptive:Open('eventhistory')end,'event times from the calendar and your event hand-ins')
