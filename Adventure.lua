-- 3.3 development: read-only activity recommendations; no quest, craft or movement automation.
local E=AetherGuide
local L=E.L
local A={}; E.Adventure=A
local pages={group='Group progression',pvp='Battlegrounds',explorer='Exploration',treasure='Treasure and rares',gold='Gold and farming',collections='Mounts and pets',events='World events',modules='Module diagnostics',travel='Travel and services',gear='Equipment alternatives'}
local pack={pvp='battlegrounds',explorer='explorer',treasure='treasure',gold='gold',collections='mounts_pets',events='world_events'}
local addons={pvp='AetherGuide_Battlegrounds',explorer='AetherGuide_Explorer',treasure='AetherGuide_Treasure',gold='AetherGuide_Gold',collections='AetherGuide_MountsPets',events='AetherGuide_WorldEvents'}
local function finite(n) return type(n)=='number' and n==n and n<math.huge and n>=0 end
local function integer(n) return finite(n) and n==math.floor(n) end
local function db()
 if not AetherGuideCharDB then return nil end
 local d=AetherGuideCharDB;d.adventure=type(d.adventure)=='table' and d.adventure or {};return d.adventure
end
local function now() return (GetServerTime and GetServerTime()) or (time and time()) or 0 end
local function fits(g,bracket)
 local side=UnitFactionGroup and UnitFactionGroup('player');local lvl=UnitLevel and UnitLevel('player')
 return (g.faction=='Both' or g.faction==side) and (not lvl or (lvl>=(g.minLevel or 1) and (not bracket or lvl<=(g.maxLevel or 60))))
end
local function add(rows,t,fn,tip) rows[#rows+1]={text=t,onClick=fn,tooltip=tip} end
local STATE={ready='loaded',failed='failed',loading='loading',registered='not loaded yet'}
local KIND={vendor='Vendor',trainer='Trainer',flight='Flight master',inn='Innkeeper'}
-- Loaders answer with a code (MISSING, DISABLED...) or a sentence.
local function Why(why) if type(why)~='string' or why:match('^[A-Z_]+') then return L["This pack isn't installed."] end;return L[why] end
local function say(t) if print then AetherGuide.Out('AetherGuide: '..L[t]) end end
function A:IsPage(page) return pages[page]~=nil end
function A:HomeRows(rows,open)
 for _,key in ipairs({'group','pvp','explorer','treasure','gold','collections','events','travel','gear','modules'}) do local k=key;add(rows,L[pages[k]],function() open(k) end) end
end
function A:Guides(page)
 local out={};local source=E:GetAllGuides()
 for _,g in pairs(source) do
  if ((page=='group' and g.category=='Group route (12-60)') or (pack[page] and g.pack==pack[page])) and fits(g,page=='pvp' or page=='gold' or page=='group') then out[#out+1]=g end
 end
 table.sort(out,function(a,b) return a.id<b.id end);return out
end
-- Group answers are observations, not guarantees of prerequisites or shareability.
function A:GroupStatus(qid)
 if not integer(qid) or qid<1 or not E.Party then return nil end
 local p=E.Party;local members=p:Units();local result={total=#members,missing={},unknown=0,active=0,done=0,localState=p:QuestState(qid)}
 for _,unit in ipairs(members) do
  local name,realm;if UnitName then name,realm=UnitName(unit) end
  name=E.Plain(name);realm=E.Plain(realm);if name and realm and realm~='' then name=name..'-'..realm end
  local answer=name and p.GetQuestAnswer and p:GetQuestAnswer(name,qid)
  if answer==0 then result.missing[#result.missing+1]=name elseif answer==1 then result.active=result.active+1 elseif answer==2 then result.done=result.done+1 else result.unknown=result.unknown+1 end
 end
 return result
end
-- Candidate completion is explicit player evidence, keyed by semantic step identity
-- plus an occurrence ordinal, rather than raw index alone. No proximity auto-claim.
local markKeys=setmetatable({}, {__mode="k"})
function A:MarkKey(g,i)
 local s=i and g and g.steps and g.steps[i];if not s then return nil end
 local cached=markKeys[g]
 if not cached or cached.revision~=E.registryRevision or cached.count~=#g.steps then
  cached={revision=E.registryRevision,count=#g.steps,keys={}};local occurrences={}
  for j,v in ipairs(g.steps) do local fp=E:StableStepIdentity(v);occurrences[fp]=(occurrences[fp] or 0)+1;cached.keys[j]=g.id..":"..fp..":"..occurrences[fp] end
  markKeys[g]=cached
 end
 return cached.keys[i]
end
function A:IsMarked(g,i)
 local d=db();if not d or type(d.marks)~="table" or next(d.marks)==nil then return false end;local key=self:MarkKey(g,i);return key and d.marks[key]~=nil or false
end
function A:Mark(g,i,value)
 if not g or not (g.pack=='explorer' or g.pack=='treasure' or g.pack=='mounts_pets' or g.pack=='world_events') then return false end
 local d=db();local k=self:MarkKey(g,i);if not d or not k then return false end
 d.marks=type(d.marks)=='table' and d.marks or {}
 if not value then d.marks[k]=nil;return true end
 local count=0;for _ in pairs(d.marks) do count=count+1 end
 if count>=10000 and not d.marks[k] then return false end
 d.marks[k]={observed=now(),source='manual'};return true
end
function A:Nearby(page,mid,x,y)
 if not (finite(x) and x<=1 and finite(y) and y<=1 and mid) then return {} end
 local out={};local R,N=E.ReferenceWorld,E.TerrainNavigation;local z=R and R:Zone(mid)
 local start=z and N and N:Locate(z,x,y)
 for _,g in ipairs(self:Guides(page)) do for i,s in ipairs(g.steps) do
  -- Filter by authored map before calling dynamic waypoint APIs.
  if s.zoneMapId==mid and E:IsStepApplicable(s) and not self:IsMarked(g,i) then
   local m,a,b=E:GetStepPoint(s)
   if m==mid and finite(a) and finite(b) then
    local node=z and N and N:Locate(z,a,b)
    local dist=z and N:Distance(z,x,y,a,b) or math.sqrt((x-a)^2+(y-b)^2)*100
    out[#out+1]={g=g,i=i,s=s,distance=dist,unit=z and L['yards'] or L['map %'],region=start and node and true or false,node=node}
   end
  end
 end end
 table.sort(out,function(a,b) if a.region~=b.region then return a.region end;if a.distance~=b.distance then return a.distance<b.distance end;if a.g.id~=b.g.id then return a.g.id<b.g.id end;return a.i<b.i end)
 -- Bounded list, ordered by coarse terrain endpoint availability and distance.
 -- Actual connectivity is evaluated by the existing asynchronous arrow.
 while #out>25 do out[#out]=nil end
 return out
end
-- Player-observed realized gold, not speculative AH prices. Copper integers only.
function A:RecordFarm(guideId,minutes,revenue,cost)
 local g=E:GetGuide(guideId);local d=db()
 if not d or not g or g.pack~='gold' or not finite(minutes) or minutes<=0 or minutes>1440 or not integer(revenue) or not integer(cost) or revenue>1e12 or cost>1e12 then return false end
 d.farms=type(d.farms)=='table' and d.farms or {};d.farms[#d.farms+1]={id=guideId,minutes=minutes,revenue=revenue,cost=cost,time=now()};while #d.farms>100 do table.remove(d.farms,1) end;return true
end
function A:FarmSummary(id)
 local d=db();local n,minutes,net=0,0,0
 for _,s in ipairs(d and d.farms or {}) do if s.id==id and finite(s.minutes) and s.minutes>0 and finite(s.revenue) and finite(s.cost) then n=n+1;minutes=minutes+s.minutes;net=net+s.revenue-s.cost end end
 return n,minutes,minutes>0 and net*60/minutes or nil
end
-- Event availability: exact localized calendar title, current day only; no guessed dates.
function A:CalendarToday()
 local C=C_Calendar;local getDate=(C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) or (C and C.GetDate);if not (C and getDate and C.GetNumDayEvents and C.GetDayEvent) then return nil,'The calendar isn\'t available.' end
 local ok,d=pcall(getDate);if not ok or type(d)~='table' or not integer(d.monthDay) then return nil,'The calendar didn\'t give today\'s date.' end
 local success,n=pcall(C.GetNumDayEvents,0,d.monthDay);if not success or not integer(n) then return nil,'The calendar didn\'t list today\'s events.' end
 local out={};for i=1,math.min(n,100) do local good,event=pcall(C.GetDayEvent,0,d.monthDay,i);if good and type(event)=='table' and type(event.title)=='string' then out[#out+1]=event.title end end
 table.sort(out);return out
end
function A:EventStatus(g,events)
 for _,title in ipairs(events or {}) do if title:lower()==g.title:lower() then return L["On the calendar today: check its start and end times"] end end
 for _,s in ipairs(g.steps or {}) do if s.questId and C_QuestLog and C_QuestLog.IsOnQuest then local ok,v=pcall(C_QuestLog.IsOnQuest,s.questId);if ok and v==true then return L['You have one of its quests; the event may still not be on'] end end end
 return L['Not sure it\'s on: check the calendar or the quest giver']
end
function A:Rows(page,rows,open,pick)
 if page=='modules' then
  local total=0;for _,m in ipairs(E:ModuleHealth()) do total=total+(m.sourceBytes or 0);add(rows,(L['%s: %s · %d KiB']):format(m.name,L[STATE[m.state] or m.state],math.floor((m.sourceBytes or 0)/1024))..(m.durationMs and (L[' · loaded in %.1f ms']):format(m.durationMs) or ''),nil,m.error) end
  add(rows,(L['Data waiting to load: %.2f MiB']):format(total/1048576));if E.ReferenceWorld and E.ReferenceWorld.TerrainMemory then local n,bytes=E.ReferenceWorld:TerrainMemory();add(rows,(L['Terrain in memory: %d maps · %.0f KiB']):format(n,bytes/1024)) end;add(rows,L['A part that failed to load needs a /reload once it\'s fixed.']);return
 elseif page=='travel' then
  local R=E.ReferenceWorld;local m,x,y=R:PlayerPoint();if not m then add(rows,L['Your map isn\'t known right now.']);return end
  for _,kind in ipairs({'vendor','trainer','flight','inn'}) do local s=R:Nearest(m,x,y,kind,UnitFactionGroup and UnitFactionGroup('player'));if s then add(rows,('%s: %s (%.1f, %.1f)'):format(L[KIND[kind]],s[2],s[5],s[6]),nil,L['From our map data; not checked in your game']) end end;return
 elseif page=='gear' then
  local G=E.Endgame;if not G or not E:LoadEndgame() then add(rows,L['The Endgame pack isn\'t installed.']);return end
  local seen={};for _,g in ipairs(E:GetOrderedGuides()) do if g.pack=='endgame' and fits(g) then for _,v in ipairs(G:GearCandidates(g)) do if not seen[v.itemId] then seen[v.itemId]=true;add(rows,E:ItemName(v.itemId)..' — '..tostring(v.gain or '?'),nil,v.note) end end end end;return
 elseif page=='group' then
  local ok,why=E:LoadCampaignFamily('group');if not ok then add(rows,Why(why));return end
  local s=E:GetActiveStep();local q=s and s.questId;local status=q and self:GroupStatus(q)
  if status then add(rows,(L['Quest %d: %d on it, %d done, %d without it, %d not known']):format(q,status.active,status.done,#status.missing,status.unknown),function() E.Party:Ask(q);open('group') end,L['Click to ask your group again. Nobody accepts quests for you.']);for _,name in ipairs(status.missing) do add(rows,(L['Doesn\'t have it: %s']):format(name)) end end
  local _,idx,active=E:GetActiveStep();if active and idx then local seen={};if q then seen[q]=true end;local n=0;for i=idx,math.min(#active.steps,idx+30) do local st=active.steps[i];local id=st.questId;if id and id>0 and not seen[id] and E:IsStepApplicable(st) and not E:IsStepSkipped(active.id,i) then seen[id]=true;local v=self:GroupStatus(id);if v then n=n+1;local quest=id;add(rows,(L['Coming up: quest %d · %d without it, %d not known']):format(id,#v.missing,v.unknown),function() E.Party:Ask(quest);open('group') end,L['Click to ask about this quest. Someone without it may still not be able to take it.']) end;if n>=5 then break end end end end
 else
  local ok,why=E:LoadAdaptivePack(addons[page]);if not ok then add(rows,Why(why));return end
 end
 local today
 if page=='explorer' or page=='treasure' then
  local m,x,y=E.ReferenceWorld:PlayerPoint();for _,v in ipairs(self:Nearby(page,m,x,y)) do local a=v;add(rows,('%.1f %s · %s'):format(a.distance,a.unit,a.s.note or a.g.title),function() pick(a.g,a.i) end,L['A rough distance: follow the arrow. Mark finds yourself with /ag markdiscovery.']) end
 elseif page=='events' then local events,why=self:CalendarToday();today=events;if events then for _,title in ipairs(events) do add(rows,(L['On the calendar today: %s']):format(title)) end;if E.GuideEvidence then add(rows,L['Event times and your hand-ins'],function()open('eventhistory')end) end else add(rows,L[why]) end
 elseif page=='pvp' then
  local G=E.Endgame;if G then for _,id in ipairs((UnitFactionGroup and UnitFactionGroup('player')=='Horde') and {889,510,729,2798} or {890,509,730,2799}) do local rep=G:Reputation(id);if rep then add(rows,('%s: %s (%s/%s)'):format(rep.faction or tostring(id),rep.name or '?',tostring(rep.current or '?'),tostring(rep.maximum or '?'))) end end end
 end
 for _,g in ipairs(self:Guides(page)) do local guide=g;local suffix=''
  if page=='gold' then local n,_,rate=self:FarmSummary(g.id);suffix=rate and (L[' · %.2f gold an hour (%d runs)']):format(rate/10000,n) or L[' · no runs recorded']
  elseif page=='events' then suffix=' · '..self:EventStatus(g,today)
  elseif page=='collections' or page=='treasure' or page=='explorer' then local n=0;for i in ipairs(g.steps) do if self:IsMarked(g,i) then n=n+1 end end;suffix=(L[' · %d marked']):format(n) end
  add(rows,g.title..suffix,function() pick(guide) end)
 end
end
E:RegisterSlash('adventure',function(rest) E.Adaptive:Open(rest~='' and rest or 'home') end,'activity center: groups, battlegrounds, exploration, gold, events and more')
E:RegisterSlash('markdiscovery',function(rest)
 local g=E:GetActiveGuide();local _,i=E:GetActiveStep();if not i then i=AetherGuideCharDB and AetherGuideCharDB.stepIndex end
 say(A:Mark(g,i,rest~='undo') and 'Marked.' or 'Pick a collection, event, explorer or treasure step first.')
end,'mark this step found by hand (undo to clear)')
E:RegisterSlash('farmrecord',function(rest)
 local id,m,r,c=rest:match('^%s*(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s*$')
 if id and E:EnsureGuideLoaded(id) and A:RecordFarm(id,tonumber(m),tonumber(r),tonumber(c)) then say('Run saved.') else say('Usage: /ag farmrecord <gold guide id> <minutes> <earned, in copper> <spent, in copper>') end
end,'record a gold farming run: time, earned, spent')
