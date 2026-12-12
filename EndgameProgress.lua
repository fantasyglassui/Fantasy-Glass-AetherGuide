-- Character-local, opt-in endgame progression. Missing API data never completes a step.
local E=AetherGuide
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)
-- Possible endgame quest rewards (AetherGuide_Rewards, a free data pack),
-- loaded the first time the gear comparison needs them.
function E:RewardCandidates()
 if not self.EndgameRewardCandidates and self.ReferenceWorld then self.ReferenceWorld:Load("AetherGuide_Rewards") end
 return self.EndgameRewardCandidates or {}
end
local G={}; E.Endgame=G
local actions={CHECKLIST=true,ACQUIRE=true,EQUIP=true,REPUTATION=true,ATTUNE=true,INSTANCE=true,BOSS=true,ENCHANT=true}
local factions={argent_dawn={529,'Argent Dawn'},timbermaw_hold={576,'Timbermaw Hold'},cenarion_circle={609,'Cenarion Circle'},thorium_brotherhood={59,'Thorium Brotherhood'},zandalar_tribe={270,'Zandalar Tribe'},hydraxian_waterlords={749,'Hydraxian Waterlords'}}
local standings={'Hated','Hostile','Unfriendly','Neutral','Friendly','Honored','Revered','Exalted'}
local widths={36000,3000,3000,3000,6000,12000,21000,0}
local function state()
 if not AetherGuideCharDB then return {} end
 AetherGuideCharDB.endgame=AetherGuideCharDB.endgame or {}; return AetherGuideCharDB.endgame
end
function E:LoadEndgame()
 if self:GetPacks().endgame then return true end
 if not (C_AddOns and C_AddOns.LoadAddOn) then return false,'LoadAddOn unavailable' end
 local ok,v,why=pcall(C_AddOns.LoadAddOn,'AetherGuide_Endgame'); return ok and v and self:GetPacks().endgame~=nil,why or (not ok and v)
end
function G:IsAction(a) return actions[a]==true end
function G:Reputation(id)
 local standing,lo,hi,value,faction
 if C_Reputation and C_Reputation.GetFactionDataByID then
  local ok,d=pcall(C_Reputation.GetFactionDataByID,id)
  if ok and d then standing,lo,hi,value,faction=d.reaction,d.currentReactionThreshold,d.nextReactionThreshold,d.currentStanding,d.name end
 end
 if not standing and GetFactionInfoByID then local ok,name,_,s,a,b,c=pcall(GetFactionInfoByID,id); if ok and name then standing,lo,hi,value,faction=s,a,b,c,name end end
 faction=E.Plain(faction)
 if type(standing)~='number' or not standings[standing] then return nil end
 return {standing=standing,name=standings[standing],faction=type(faction)=='string' and faction~='' and faction or nil,current=type(value)=='number' and type(lo)=='number' and math.max(0,value-lo) or nil,maximum=type(hi)=='number' and type(lo)=='number' and math.max(0,hi-lo) or nil}
end
function G:Remaining(id,target)
 local r=self:Reputation(id); if not r or not standings[target] then return nil end
 if r.standing>=target then return 0 end
 if not r.current or not r.maximum then return nil end
 local remaining=math.max(0,r.maximum-r.current)
 for i=r.standing+1,target-1 do remaining=remaining+widths[i] end
 return remaining
end
function G:Target(id) local t=state().repTargets; local v=t and t[id]; return standings[v] and v or 7 end
function G:SetTarget(id,target)
 if type(id)~='number' or not standings[target] then return false end
 local s=state();s.repTargets=s.repTargets or {};s.repTargets[id]=target;return true
end
function G:Complete(s,g,idx)
 local a=s.action
 if a=='BOSS' and g and g.kind=='walkthrough' and s.bossIndex and E.Walkthrough then return E.Walkthrough:StepDone(g,s) end
 if a=='ACQUIRE' then local get=C_Item and C_Item.GetItemCount or GetItemCount; if not get or not s.itemId then return false end;local ok,n=pcall(get,s.itemId,false);return ok and type(n)=='number' and n>=(s.count or 1) end
 if a=='EQUIP' then if not GetInventoryItemID or not s.itemId then return false end;for slot=1,19 do if GetInventoryItemID('player',slot)==s.itemId then return true end end;return false end
 if a=='REPUTATION' then local r=self:Reputation(s.factionId);return r~=nil and r.standing>=(s.standing or self:Target(s.factionId)) end
 if a=='ATTUNE' then if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and s.questId) then return false end;return C_QuestLog.IsQuestFlaggedCompleted(s.questId)==true end
 if a=='INSTANCE' and s.instanceId and GetInstanceInfo then local _,_,_,_,_,_,_,id=GetInstanceInfo();return id==s.instanceId end
 -- BOSS and ENCHANT are explicitly manual without verified encounter/enchant identifiers.
 return false
end
function G:Progress(g)
 local done,total,unknown=0,0,0
 for i,s in ipairs(g.steps) do if E:IsStepApplicable(s) and not s.optional then
  total=total+1
  if s.questId and s.questId>0 and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then if C_QuestLog.IsQuestFlaggedCompleted(s.questId) then done=done+1 end
  elseif self:IsAction(s.action) and self:Complete(s,g,i) then done=done+1 else unknown=unknown+1 end
 end end
 return done,total,unknown
end
function G:Recommendations()
 local out={};local side=UnitFactionGroup and UnitFactionGroup('player');local level=UnitLevel and UnitLevel('player') or 1
 for _,g in pairs(E:GetAllGuides()) do if g.pack=='endgame' and (g.faction=='Both' or g.faction==side) and level>=(g.minLevel or 60) then
  local done,total,unknown=self:Progress(g); local progress=E:GetGuideProgressPercent(g);local priority=(g.purpose=='attunement' and 30 or g.purpose=='gearing' and 20 or 10)
  local remaining=g.reputationFactionId and self:Remaining(g.reputationFactionId,self:Target(g.reputationFactionId)); if (progress<100 and remaining~=0) or (remaining and remaining>0) then out[#out+1]={guide=g,done=done,total=total,unknown=unknown,progress=progress,priority=priority} end
 end end
 table.sort(out,function(a,b) if a.priority~=b.priority then return a.priority>b.priority end;if a.progress~=b.progress then return a.progress>b.progress end;return a.guide.id<b.guide.id end);return out
end
-- Role-based relative stat scores: compare within a slot, not between slots.
local weights={tank={ITEM_MOD_STAMINA_SHORT=2,ITEM_MOD_DEFENSE_SKILL_RATING_SHORT=3,ITEM_MOD_DODGE_RATING_SHORT=2,ITEM_MOD_PARRY_RATING_SHORT=2,ITEM_MOD_BLOCK_RATING_SHORT=1.5,ITEM_MOD_ARMOR_SHORT=.05},healer={ITEM_MOD_INTELLECT_SHORT=1.5,ITEM_MOD_SPIRIT_SHORT=1,ITEM_MOD_HEALING_DONE_SHORT=2,ITEM_MOD_MANA_REGENERATION_SHORT=2},melee={ITEM_MOD_STRENGTH_SHORT=2,ITEM_MOD_AGILITY_SHORT=1.5,ITEM_MOD_ATTACK_POWER_SHORT=1,ITEM_MOD_HIT_RATING_SHORT=2,ITEM_MOD_CRIT_RATING_SHORT=1.5},caster={ITEM_MOD_INTELLECT_SHORT=1,ITEM_MOD_SPELL_POWER_SHORT=2,ITEM_MOD_SPELL_DAMAGE_DONE_SHORT=2,ITEM_MOD_HIT_SPELL_RATING_SHORT=2,ITEM_MOD_CRIT_SPELL_RATING_SHORT=1.5}}
function G:Role() local r=state().role;return weights[r] and r or 'class' end
function G:RoleScore(link,role)
 local w=weights[role]; local get=C_Item and C_Item.GetItemStats or GetItemStats
 if not w or not get or not link then return nil end
 local ok,stats=pcall(get,link);if not ok or type(stats)~='table' then return nil end
 local score,known=0,false;for k,v in pairs(stats) do if w[k] and type(v)=='number' then score=score+w[k]*v;known=true end end
 return known and score or nil
end
function G:GearCandidates(g)
 local out,seen,quests={}, {}, {};if not E.Gear then return out end
 local function candidate(id,note,qid)
  if not id or seen[id] then return end;seen[id]=true
  local ok,c=pcall(E.Gear.Compare,E.Gear,id,self:Role())
  if ok and c then out[#out+1]={itemId=id,slot=c.slot,gain=c.gain,wearable=c.wearable,note=note,questId=qid} end
 end
 for _,s in ipairs(g.steps) do if E:IsStepApplicable(s) then
  if s.questId and s.action=='TURNIN' then quests[s.questId]=true end
  if s.itemId then candidate(s.itemId,s.note) end
 end end
 for _,r in ipairs(E:RewardCandidates()) do if quests[r.questId] then candidate(r.itemId,r.name..' — '..r.questName..' (reference reward candidate)',r.questId) end end
 table.sort(out,function(a,b)if a.gain~=b.gain then return a.gain>b.gain end;return a.itemId<b.itemId end);return out
end
function G:Materials(g)
 local totals={};local get=C_Item and C_Item.GetItemCount or GetItemCount
 for _,s in ipairs(g.steps) do if E:IsStepApplicable(s) and (s.action=='BUY' or s.action=='ACQUIRE') and s.itemId then totals[s.itemId]=math.max(totals[s.itemId] or 0,s.count or 1) end end
 local out={};for id,need in pairs(totals) do local have;if get then local ok,v=pcall(get,id,false);if ok and type(v)=='number' then have=v end end;out[#out+1]={itemId=id,need=need,have=have,remaining=have and math.max(0,need-have) or nil} end
 table.sort(out,function(a,b)return a.itemId<b.itemId end);return out
end
function G:Readiness()
 local side=UnitFactionGroup and UnitFactionGroup('player');local level=UnitLevel and UnitLevel('player') or 1;local out={}
 for _,g in pairs(E:GetAllGuides()) do if g.pack=='endgame' and (g.faction=='Both' or g.faction==side) and (g.minLevel or 60)<=level then
  local done,total,unknown=self:Progress(g)
  local r={guide=g,done=done,total=total,unknown=unknown,materials=self:Materials(g),purpose=g.purpose}
  if g.reputationFactionId then r.reputation=self:Remaining(g.reputationFactionId,self:Target(g.reputationFactionId)) end
  out[#out+1]=r
 end end
 table.sort(out,function(a,b)return a.guide.id<b.guide.id end);return out
end
local panel
local L=E.L or setmetatable({},{__index=function(_,k) return k end})
local roleNames={class=L["your class's usual role"],tank=L["tank"],healer=L["healer"],melee=L["melee damage"],caster=L["caster damage"]}
-- The client's own words for standings and faction names where it has them.
local function standingName(i) return (_G and _G["FACTION_STANDING_LABEL"..i]) or L[standings[i]] end
local function factionName(f)
 if GetFactionInfoByID then local ok,name=pcall(GetFactionInfoByID,f[1]);if ok and name then return name end end
 return L[f[2]]
end
function G:Open()
 local ok,why=E:LoadEndgame(); if not ok then AetherGuide.Out(L["AetherGuide: the Endgame pack isn't installed."]..(why and (' ('..tostring(why)..')') or ''));return end
 if not E.Panels then return end
 if not panel then panel=E.Panels:Create({name='AetherGuideEndgamePanel',key='endgame',title=L["AetherGuide: Endgame"],width=480,height=390});panel.list=E.Panels:List(panel,17,18);panel.list:SetPoint('TOPLEFT',12,-38);panel.list:SetPoint('BOTTOMRIGHT',-12,12) end
 local rows={{text=(L["Role: %s (click to change)"]):format(roleNames[self:Role()] or self:Role()),onClick=function() local roles={'class','tank','healer','melee','caster'};for i,r in ipairs(roles) do if r==G:Role() then state().role=roles[i%#roles+1];break end end;G:Open() end}}
 for _,k in ipairs({'argent_dawn','timbermaw_hold','cenarion_circle','thorium_brotherhood','hydraxian_waterlords','zandalar_tribe'}) do local f=factions[k];local r=self:Reputation(f[1]);local rem=self:Remaining(f[1],self:Target(f[1]));rows[#rows+1]={text=(L["%s: %s, aiming for %s (%s rep to go)"]):format(factionName(f),(r and r.name) or L["not met yet"],standingName(self:Target(f[1])),rem and tostring(rem) or '?'),tooltip=L["Click to change the standing you're aiming for."],onClick=function() G:SetTarget(f[1],G:Target(f[1])%8+1);G:Open() end} end
 rows[#rows+1]={text=L["What to do next (click to open the guide):"]}
 for _,r in ipairs(self:Recommendations()) do local g=r.guide;rows[#rows+1]={text=(L["%s: %d%% done"]):format(g.title,r.progress),tooltip=(L["%d of %d steps done. Check the raid's own requirements too."]):format(r.done,r.total),onClick=function() E:SelectGuide(g.id);panel:Hide() end} end
 local g=E:GetActiveGuide();if g and g.pack=='endgame' then for _,m in ipairs(self:Materials(g)) do rows[#rows+1]={text=(L["  %s: %s of %d"]):format(E:ItemName(m.itemId),tostring(m.have or '?'),m.need),tooltip=L["How many are in your bags, against the most this guide asks for at once."]} end; for _,c in ipairs(self:GearCandidates(g)) do rows[#rows+1]={text=(L["%s: about %d%% better than what you wear"]):format(E:ItemName(c.itemId),math.floor(c.gain*100)),tooltip=(c.note or '')..(c.wearable and '' or '\n'..L["You may not be able to wear this yet."])} end end
 panel.list:SetItems(rows);panel:Show()
end
E:RegisterSlash('endgame',function(rest)
 if rest=='repeat' then
  local g=E:GetActiveGuide();if g and g.reputationFactionId then
   local remaining=G:Remaining(g.reputationFactionId,G:Target(g.reputationFactionId));if remaining==0 then AetherGuide.Out(L["AetherGuide: you've reached your reputation goal."]);return end
   for i,s in ipairs(g.steps) do if s.note and s.note:find('Optional, repeatable:',1,true) then E:JumpToStep(i);return end end
  end
  AetherGuide.Out(L["AetherGuide: this guide has no repeatable hand-ins."]);return
 end
 local k,t=(rest or ''):match('^rep%s+(%d+)%s+(%d+)$');if k then AetherGuide.Out(G:SetTarget(tonumber(k),tonumber(t)) and L["AetherGuide: reputation goal saved."] or L["AetherGuide: that isn't a faction and standing (1-8) I know."]);return end
 local role=(rest or ''):match('^role%s+(%a+)$');if role and (role=='class' or weights[role]) then state().role=role;AetherGuide.Out((L["AetherGuide: endgame role set to %s."]):format(roleNames[role] or role));return end
 G:Open()
end,'endgame dashboard: reputation goals, gear and what to do next at 60 (/ag endgame role tank||healer||melee||caster)')
E:RegisterNoteLine('endgameConfirm',function(s,g) if s and G:IsAction(s.action) and (s.action=='CHECKLIST' or (s.action=='BOSS' and not s.bossIndex) or s.action=='ENCHANT') then return (E.L and E.L["Do this yourself, then click Next."]) or "Do this yourself, then click Next." end end,12)
