-- Campaign 2. A route decision reads the personal log. A planned stop,
-- missing API or another player's progress is never a quest receipt.
local E=AetherGuide
local L={}
E.CampaignIntelligence=L
local function level()
    return math.max(tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 0,E.knownLevel or 0)
end
local function read(fn,id)
    if type(fn)~="function" then return end
    local ok,v=pcall(fn,id)
    if ok then
        v=E.Plain(v)
        if type(v)=="boolean" then return v end
    end
end
local function on(q) return read(C_QuestLog and C_QuestLog.IsOnQuest,q) end
local function reason(code,text,q,i)
    return {code=code,text=text,quest=q,index=i}
end
local function missing(g,q)
    local i=E.StepChecks.FirstAccept(g,q)
    if i and E:IsStepSkipped(g.id,i) then
        return reason("skipped","Pickup #"..q.." was skipped. Review it before restoring.",q,i)
    end
    if i then return reason("pickup","Pick up #"..q.." before continuing.",q,i) end
    return reason("unknown","Check quest log for #"..q..". No applicable pickup is recorded here.",q)
end

-- Follow only authored prerequisites. A one-of rule must not silently choose
-- a branch. The path set bounds cyclic imports and repeated dependencies.
local function trace(g,s,seen,depth)
    local q=s.questId
    if depth>16 or seen[q] then return reason("cycle","Review the prerequisite chain for #"..q..".",q) end
    seen[q]=true
    if E:IsQuestDone(q) then return end
    local held=on(q)
    if held==nil then return reason("log","Check quest log for #"..q..".",q) end
    if held then
        if depth>1 then return reason("handin","Finish and hand in #"..q.." first.",q) end
        return
    end
    for _,v in ipairs(s.excl or {}) do
        if E:IsQuestDone(v) or on(v) then return reason("exclusive","Conflicts with #"..v..". Check the chosen branch.",v) end
        if on(v)==nil then return reason("log","Check the conflicting quest #"..v..".",v) end
    end
    local pre=s.pre or {}
    local need=tonumber(s.preNeed) or #pre
    local have,todo,unique=0,{},{}
    for _,v in ipairs(pre) do
        local n=tonumber(v)
        if n and not unique[n] then
            unique[n]=true
            if E:IsQuestDone(n) then have=have+1 else todo[#todo+1]=n end
        end
    end
    if need<0 or need%1~=0 or need>have+#todo then return reason("invalid","Review prerequisite data for #"..q..".",q) end
    if have<need then
        if need-have<#todo then
            local b=reason("choice",("Need %d of these hand-ins  /  %s"):format(need-have,table.concat(todo,", ")),q)
            b.options=todo
            return b
        end
        local v=todo[1]
        local i=E.StepChecks.FirstAccept(g,v)
        if on(v) then
            return (E.CampaignRecovery and E.CampaignRecovery:Failure(v)) or reason("handin","Finish and hand in #"..v.." first.",v)
        end
        if on(v)==nil then return reason("log","Check quest log for #"..v..".",v) end
        if not i or E:IsStepSkipped(g.id,i) then return missing(g,v) end
        return trace(g,g.steps[i],seen,depth+1) or missing(g,v)
    end
    if s.minLevel and not tonumber(s.minLevel) then return reason("invalid","Check level requirements for #"..q..".",q) end
    if s.minLevel and level()<tonumber(s.minLevel) then
        return reason("level","Reach level "..s.minLevel.." before picking up #"..q..".",q)
    end
    if E:QuestAvailability(s,g)~="ok" then return reason("wait","Check pickup requirements for #"..q..".",q) end
end

function L:Block(g,i)
    local s=g and g.steps[i]
    if not s or not s.questId or E:IsQuestDone(s.questId) or E:IsStepSkipped(g.id,i) then return end
    if not E:IsStepApplicable(s) then return reason("filter","Review class, race and route choice.",s.questId) end
    if E.CampaignEligibility and E.CampaignEligibility:Review(g,s) then
        return reason("faction","Check quest log and faction with the giver for #"..s.questId..". Sources disagree.",s.questId)
    end
    local failed=E.CampaignRecovery and E.CampaignRecovery:Failure(s.questId)
    if failed then return failed end
    if s.action=="ACCEPT" then
        if s.questId==90865 and g.faction=="Alliance" and s.zoneMapId==2482
            and s.pre and s.pre[1]==94782 and on(90865)==false then
            return reason("unknown","Check #90865 with Eluneth. The Horde prerequisite cannot establish Alliance access.",94782)
        end
        return trace(g,s,{},1)
    end
    if s.action~="COMPLETE" and s.action~="TURNIN" then return end
    local held=on(s.questId)
    if held==nil then return reason("log","Check quest log for #"..s.questId..".",s.questId) end
    if not held then
        local pickup=E.StepChecks.FirstAccept(g,s.questId)
        if pickup then
            local issue=trace(g,g.steps[pickup],{},1)
            if issue then return issue end
        end
        return missing(g,s.questId)
    end
    if s.action=="COMPLETE" and E.ClassProgression then
        local hint=E.ClassProgression:Requirement(s)
        if hint then return reason("training",hint,s.questId) end
    end
    if s.action=="TURNIN" then
        local ready=read(C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete,s.questId)
        if not ready then
            return reason(ready==false and "unfinished" or "log","Check quest log before handing in #"..s.questId..".",s.questId)
        end
    end
end

function L:Managed(g)
    return g and E.CampaignJourney and E.CampaignJourney:Managed(g)
end
function L:Barrier(s)
    return not s or s.warn or s.protected or s.escort or s.timed or s.timer or s.class
        or s.dungeon or s.elite or s.transport or s.indoor or s.floor or s.risk
        or s.pre or s.excl or s.optional or s.choice or s.gameWaypoint
end

-- Compare short, homogeneous runs only. Both approaches use exactly the same
-- entrance and exit. The terrain service may withhold any unverified leg.
function L:Optimize(g,i,p)
    local O=E.GuideOptimization
    local nav=E.ReferenceWorld
    if not O or not nav or not nav.PlayerPoint or not self:Managed(g) or self:Barrier(g.steps[i])
        or (AetherGuideCharDB and AetherGuideCharDB.campaignRepair) or (E.IsHardcoreProfile and E:IsHardcoreProfile(g))
        or p.hardcore or p.duo or p.pace=="careful" or p.pace=="thorough" or p.pace=="shared"
        or (InCombatLockdown and InCombatLockdown()) then return end
    if p.pace~="quick" and not E:GetSetting("optimizedQuestHubs") then return end
    local entries=O:Window(g,i)
    if not entries or #entries<2 or #entries>6 then return end
    local exitIndex=entries[#entries].index+1
    if E.CampaignAudit then
        if not E.CampaignAudit:SafeExit(g,exitIndex) then return end
        entries=E.CampaignAudit:Remaining(g,entries)
        if not entries then return end
    else
        for k,v in ipairs(entries) do
            local step=g.steps[v.index]
            if self:Barrier(step) or (k>1 and step.section) or not O:LiveReady(g,v) then return end
        end
    end
    local exit=O:Point(g.steps[exitIndex])
    local map,x,y=nav:PlayerPoint()
    if not exit or not map or type(x)~="number" or type(y)~="number" or x<0 or x>1 or y<0 or y>1 then return end
    local result=O:DirectedHub(entries,{map=map,nx=x,ny=y},exit)
    if result and result.saving>(p.pace=="quick" and 0 or 25) then return result end
end

function L:Pick(g,anchor,current,candidates)
    local p=E.LevelingProfiles:Current()
    if current~=anchor and not E.CampaignAudit then
        for _,i in ipairs(candidates) do if i==current then return current end end
    end
    if #candidates<2 or self:Barrier(g.steps[anchor]) then return anchor end
    local plan=self:Optimize(g,anchor,p)
    if plan then
        for _,i in ipairs(candidates) do if plan.order[1]==i then return i end end
    end
    return anchor
end

function L:Forecast(g,i,p)
    local list,seen={},{}
    local plan=not E.holdFocus and (not AetherGuideDB or AetherGuideDB.smartOrder~=false) and self:Optimize(g,i,p)
    local function include(n)
        if #list>=3 or seen[n] then return end
        local s=g.steps[n]
        if not s or not E:IsStepApplicable(s) or E:IsStepSkipped(g.id,n) then return end
        if s.questId and (E:IsQuestDone(s.questId) or (s.action=="ACCEPT" and on(s.questId))) then return end
        if s.action=="COMPLETE" and on(s.questId) and E.StepChecks.IsStepComplete(s,n,g) then return end
        if n~=i and self:Block(g,n) then return end
        list[#list+1]=n
        seen[n]=true
    end
    if plan then for _,n in ipairs(plan.order) do include(n) end end
    for n=i,math.min(#g.steps,i+36) do
        include(n)
        if #list>=3 then break end
    end
    return list
end
function L:Partner(g,i)
    local ds=E.DuoSync
    if not ds or E:GetSetting("duoSyncShare")=="off" then return "Partner evidence unavailable. Check together." end
    ds:Prune()
    local s=g.steps[i]
    local matches,count=0,0
    for _,r in pairs(ds.partners) do
        count=count+1
        if not r.other and r.guideId==g.id and r.idx==i and s.questId and r.questId==s.questId then matches=matches+1 end
    end
    if count==1 and matches==1 then return "Same objective reported. Verify each player's credit." end
    if count==1 then return "Different or uncertain positions. Compare a catch-up point with /ag duo." end
    return "Partner evidence unavailable. Check together."
end

function L:SuggestionsAllowed()
    if (AetherGuideCharDB and AetherGuideCharDB.campaignRepair) or E:IsHardcoreProfile() or not E.LevelingProfiles:Current().optional or
        (E.ClassProgression and E.ClassProgression:Trip()) then return false end
    local _,i,g=E:GetActiveStep()
    return not self:Managed(g) or not self:Block(g,i)
end

function L:Rows(row,g,i)
    local p=E.LevelingProfiles:Current()
    local b=self:Block(g,i)
    if b then
        row("Next requirement  /  "..b.text)
        if b.index then
            local s=g.steps[b.index]
            row(s.note or "Check the pickup in your log.")
            if s.x and s.y then row(("Map %s  /  %.1f, %.1f"):format(tostring(s.zoneMapId),s.x,s.y)) end
        end
    end
    if p.duo then row(self:Partner(g,i)) end
    local step=g.steps[i]
    if p.pace=="thorough" and step.questId and E.QuestGraph then
        local conflicts=E.QuestGraph:RulesOut(step.questId,true) or step.excl
        if conflicts and #conflicts>0 then row("May close  /  "..table.concat(conflicts,", ")) end
    end
    if not b and not E.holdFocus and E:IsSmartOrderOn() then
        local plan=self:Optimize(g,i,p)
        if plan then row(("Verified local order  /  %s  /  about %.0f yards less"):format(table.concat(plan.order,", "),plan.saving)) end
    end
    return b
end
E:RegisterNoteLine("levelingRequirement",function(s,g,i)
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then return end
    local trip=E.ClassProgression and E.ClassProgression:Trip()
    if not g or not s or s~=g.steps[i] or not (L:Managed(g) or (trip and trip.destination==g.id)) then return end
    if trip and trip.destination==g.id and E.ClassProgression:Finished() then return "Class quest complete. Return through Journey." end
    local b=L:Block(g,i)
    if b then return b.text end
end,6)
