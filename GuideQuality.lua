-- Guide preparation and evidence layer. Never changes authored route steps,
-- protected flags, step identities, quest choices or Hardcore policy.
local E=AetherGuide
local L=E.L or setmetatable({},{__index=function(_,k)return k end})
local Q={};E.GuideQuality=Q
local profiles=setmetatable({},{__mode='k'})
local function finite(n)return type(n)=='number' and n==n and n<math.huge and n>=0 end
local function posint(n)return finite(n) and n>0 and n%1==0 end
local function row(rows,text,fn,tooltip)rows[#rows+1]={text=text,onClick=fn,tooltip=tooltip}end
local function call(fn,...)if type(fn)~='function' then return nil end;local ok,a,b,c=pcall(fn,...);if ok then return E.Plain(a),E.Plain(b),E.Plain(c) end end
local function db()local d=AetherGuideCharDB;if not d then return end;d.guideQuality=type(d.guideQuality)=='table' and d.guideQuality or {};return d.guideQuality end
local function bag(id)return call(C_Item and C_Item.GetItemCount or GetItemCount,id,false)end
local function mapName(id)local m=call(C_Map and C_Map.GetMapInfo,id);return type(m)=='table' and m.name or ('Map '..tostring(id))end
function Q:Reference(id)
 local raw=E.GuideQuestReference and E.GuideQuestReference[id];if not raw then return end
 local level,side,pre=raw:match('^(%d+)|([^|]*)|(.*)$');local out={level=tonumber(level),side=side,pre={}}
 for q in (pre or ''):gmatch('%d+') do out.pre[#out.pre+1]=tonumber(q) end;return out
end
function Q:Profile(g)
 if not g or not g.steps then return end
 local old=profiles[g];if old and old.revision==E.registryRevision then return old end
 local p={revision=E.registryRevision,steps=#g.steps,quests=0,maps={},checkpoints={},actions={},dynamic=0,static=0,optional=0,items={},review=0,requires={},reference=0}
 local quests,maps={},{};local lastMap
 for i,s in ipairs(g.steps) do
  p.actions[s.action]=(p.actions[s.action] or 0)+1
  if s.optional then p.optional=p.optional+1 end
  if s.gameWaypoint then p.dynamic=p.dynamic+1 end
  if s.x and s.y then p.static=p.static+1 end
  if s.zoneMapId and not maps[s.zoneMapId] then maps[s.zoneMapId]=true;p.maps[#p.maps+1]=s.zoneMapId end
  if i==1 or (s.zoneMapId and s.zoneMapId~=lastMap) or i%30==1 then p.checkpoints[#p.checkpoints+1]={index=i,map=s.zoneMapId,action=s.action} end
  lastMap=s.zoneMapId or lastMap
  if s.questId and s.questId>0 and not quests[s.questId] then quests[s.questId]=true;p.quests=p.quests+1;if self:Reference(s.questId) then p.reference=p.reference+1 end end
  if s.itemId and (s.action=='BUY' or s.action=='ACQUIRE' or s.action=='GATHER' or s.action=='CRAFT' or s.action=='HANDIN') then p.items[s.itemId]=math.max(p.items[s.itemId] or 0,s.count or 1) end
  if s.skillName then p.requires[s.skillName]=math.max(p.requires[s.skillName] or 0,s.skillTarget or s.stageTarget or s.skillCap or 1) end
 end
 profiles[g]=p;return p
end
-- Actual quest status is not inferred from reference faction or pre lists.
function Q:QuestEvidence(s,g)
 if not s or not posint(s.questId) then return end
 local r=self:Reference(s.questId);if not r then return end
 local v={level=r.level,side=r.side,prerequisites=r.pre,missing={},unknown=0,active=call(C_QuestLog and C_QuestLog.IsOnQuest,s.questId),done=call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted,s.questId)}
 local lvl=call(UnitLevel,'player');v.low=finite(lvl) and r.level and lvl<r.level or false
 local faction=call(UnitFactionGroup,'player');v.factionReview=(r.side=='A' and faction=='Horde') or (r.side=='H' and faction=='Alliance') or false
 for _,q in ipairs(r.pre) do local done=call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted,q);if done==false then v.missing[#v.missing+1]=q elseif done~=true then v.unknown=v.unknown+1 end end
 return v
end
-- Certain TRAVEL instructions are goals rather than destinations. Preserve the
-- saved step identity and the user's explicit Next/Skip; do not infer success.
function Q:ManualTravel(g,s,i)
 if not g or not s or s.action~='TRAVEL' then return false end
 if g.pack=='gold' then return true end
 if g.pack=='explorer' and not s.optional then return true end
 if g.pack=='treasure' and not s.optional then return true end
 return false
end
function Q:TravelEvidence(g,s,i)
 if not self:ManualTravel(g,s,i) then return nil end
 if g.pack=='explorer' or g.pack=='treasure' then return E.Adventure and E.Adventure:IsMarked(g,i) or false end
 return false
end
function Q:Upcoming(g,start,limit)
 local out={};if not g then return out end;start=math.max(1,start or 1);local seen={}
 for i=start,math.min(#g.steps,start+120) do local s=g.steps[i];if E:IsStepApplicable(s) and not E:IsStepSkipped(g.id,i) and s.action=='ACCEPT' and s.questId and not seen[s.questId] then
  seen[s.questId]=true;local v=self:QuestEvidence(s,g);if v and not v.active and not v.done and (v.low or v.factionReview or #v.missing>0 or v.unknown>0) then out[#out+1]={index=i,step=s,evidence=v};if #out>=(limit or 8) then break end end
 end end;return out
end
function Q:UpcomingMaterials(g,start)
 local items={};if not g then return {} end;start=math.max(1,start or 1)
 for i=start,math.min(#g.steps,start+60) do local s=g.steps[i];if s.itemId and E:IsStepApplicable(s) and not E:IsStepSkipped(g.id,i) and (s.action=='BUY' or s.action=='ACQUIRE' or s.action=='GATHER' or s.action=='CRAFT' or s.action=='HANDIN') then items[s.itemId]=math.max(items[s.itemId] or 0,s.count or 1) end end
 local out={};for id,n in pairs(items) do local have=bag(id);out[#out+1]={id=id,need=n,have=finite(have) and have or nil} end;table.sort(out,function(a,b)return a.id<b.id end);return out
end
function Q:Rewards(g,start,limit)
 local out,seen={},{};if not(g and E.ReferenceWorld and E.Gear) then return out end
 if not E.GuideRewardIndex then E.ReferenceWorld:Load('AetherGuide_Rewards') end
 start=math.max(1,start or 1);local checked=0
 for i=start,math.min(#g.steps,start+120) do local s=g.steps[i];if s.action=='TURNIN' and E:IsStepApplicable(s) and not E:IsStepSkipped(g.id,i) and call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted,s.questId)~=true then
  for _,id in ipairs((E.GuideRewardIndex or {})[s.questId] or {}) do if not seen[id] then seen[id]=true;checked=checked+1
   local c=call(E.Gear.Compare,E.Gear,id,E.Endgame and E.Endgame:Role());if c then out[#out+1]={item=id,quest=s.questId,index=i,compare=c} end
   if checked>=100 then break end
  end end
 end;if checked>=100 then break end end
 table.sort(out,function(a,b)if a.compare.gain==b.compare.gain then return a.item<b.item end;return a.compare.gain>b.compare.gain end)
 while #out>(limit or 12) do out[#out]=nil end;return out
end
function Q:Rows(g,idx)
 local rows={};if not g then row(rows,L['Select a guide first.']);return rows end
 local p=self:Profile(g);idx=idx or 1
 row(rows,g.title);row(rows,(L['Route: %d steps · %d quests · %d maps']):format(p.steps,p.quests,#p.maps))
 row(rows,(L['Reference quest matches: %d/%d · %d dynamic waypoints']):format(p.reference,p.quests,p.dynamic),nil,L['Reference data is not live verification.'])
 row(rows,(L['Optional steps: %d · authored coordinates: %d']):format(p.optional,p.static))
 if g.experimental then row(rows,L['Experimental guide: review each step manually.']) end
 if g.category=='Hardcore-safe route (12-60)' then row(rows,L['Reference routes are not proof of Hardcore safety.']) end
 local actions={};for a in pairs(p.actions) do actions[#actions+1]=a end;table.sort(actions);local counts={};for _,a in ipairs(actions) do counts[#counts+1]=a..': '..p.actions[a] end;row(rows,table.concat(counts,' · '))
 for name,target in pairs(p.requires) do row(rows,(L['Authored skill or cap requirement: %s %d']):format(name,target)) end
 for _,v in ipairs(self:UpcomingMaterials(g,idx)) do row(rows,(L['Upcoming item: %s — have %s, peak requirement %d']):format(E:ItemName(v.id),tostring(v.have or '?'),v.need),nil,L['Not a total consumption estimate; materials can be reused or consumed.']) end
 for _,r in ipairs(self:Upcoming(g,idx,8)) do local v=r.evidence;row(rows,(L['Review step %d: %s']):format(r.index,E:QuestTitle(r.step.questId) or tostring(r.step.questId)),nil,('Reference minimum %s; faction review %s; prerequisite flags missing %s; unknown %d.'):format(tostring(v.level),tostring(v.factionReview),table.concat(v.missing,', '),v.unknown)) end
 row(rows,L['Upcoming route checkpoints (review only)']);local n=0
 for _,c in ipairs(p.checkpoints) do if c.index>=idx then n=n+1;row(rows,('%d · %s · %s'):format(c.index,c.map and mapName(c.map) or L['Map unknown'],c.action),nil,(E.GetStepNote and E:GetStepNote(g.steps[c.index],g,c.index)) or g.steps[c.index].note);if n>=10 then break end end end
 row(rows,L['Upcoming quest reward upgrade candidates']);for _,v in ipairs(self:Rewards(g,idx,10)) do row(rows,('%s · +%.0f%% · quest %d'):format(E:ItemName(v.item),v.compare.gain*100,v.quest),nil,L['Reference reward candidate; check actual quest reward and eligibility.']) end
 return rows
end
E:RegisterSetting({key='guideQualityNotes',section='quests',default=true,label='Guide preparation and reference hints',tooltip='Show reference requirements and completion evidence without changing your quest route.'})
E:RegisterNoteLine('guideQuality',function(s,g,i)
 if not E:GetSetting('guideQualityNotes') or not(s and g) then return end
 if Q:ManualTravel(g,s,i) then return L['Arrival alone does not finish this activity. Confirm the goal with Next, or mark a verified discovery.'] end
 if s.action=='ACCEPT' then local v=Q:QuestEvidence(s,g);if v and not v.active and not v.done then
  if v.low then return (L['Reference minimum level: %d. Check the quest giver.']):format(v.level) end
  if v.factionReview then return L['Reference faction differs: verify eligibility before continuing.'] end
  if #v.missing>0 then return (L['Reference prerequisite flags not complete: %s. Alternatives may apply.']):format(table.concat(v.missing,', ')) end
 end end
 if s.gameWaypoint and not(s.x and s.y) then return L['Dynamic waypoint: requires a location from the game; check the quest log if unavailable.'] end
end,55)
E:RegisterSlash('guidecheck',function()E.Adaptive:Open('guidecheck')end,'review preparation, checkpoints and rewards for the current guide')
E:RegisterSlash('guideprepare',function()E.Adaptive:Open('guidecheck')end,'review the current guide')
-- Reference candidates are shown only when the authored map and faction do
-- not conflict. They are never injected into normal GetStepPoint.
function Q:Point(s,g)
 if not s or not g or not s.questId or s.dungeon then return nil end
 if s.action~='ACCEPT' and s.action~='TURNIN' then return nil end
 local p=E.GuidePointReference and E.GuidePointReference[tostring(s.questId)..':'..s.action];if not p then return nil end
 if s.zoneMapId and s.zoneMapId~=p[1] then return nil end
 local r=self:Reference(s.questId);local f=call(UnitFactionGroup,'player');if r and ((r.side=='A' and (g.faction=='Horde' or f=='Horde')) or (r.side=='H' and (g.faction=='Alliance' or f=='Alliance'))) then return nil end
 if s.gameWaypoint and not(s.x and s.y) then return p,'dynamic' end
 if s.x and s.y and s.zoneMapId and (s.note or ''):lower():find(p[5]:lower(),1,true) then
  local scale=s.coordUnit=='normalized' and 100 or 1;local d=((s.x*scale-p[2])^2+(s.y*scale-p[3])^2)^.5
  if d>2 then return p,'review' end
 end
end
E:RegisterNoteLine('guideReferencePoint',function(s,g)
 if E:GetSetting('guideQualityNotes') then local p,kind=Q:Point(s,g);if p then return (L['Reference candidate: %s, map %d (%.1f, %.1f). Verify in game.']):format(p[5],p[1],p[2],p[3]) end end
end,56)
-- Explicit user selection only, and never if the Hardcore profile is active.
E:RegisterSlash('referencepoint',function()
 local s,_,g=E:GetActiveStep();local p,kind=Q:Point(s,g)
 if E.IsHardcoreProfile and E:IsHardcoreProfile() then print(L['Reference-only waypoints are not enabled for Hardcore.']);return end
 if not p or kind~='dynamic' or E:GetStepPoint(s) then print(L['No missing waypoint with a reference candidate.']);return end
 E:SetWaypoint({zoneMapId=p[1],x=p[2],y=p[3]},true);print(L['Reference candidate selected. Check the actual NPC and quest.'])
end,'set the current missing waypoint to its reference candidate, manually')
