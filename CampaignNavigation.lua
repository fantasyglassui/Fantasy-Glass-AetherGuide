-- One decision for the current campaign arrow, native waypoint and map pins.
-- This never changes the chosen route or accepts a transport plan.
local E=AetherGuide
local N={}
E.CampaignNavigation=N

local function current(s)
    local c=AetherGuideCharDB
    if not c or not s or not c.activeGuideId then return end
    local g=E:GetActiveGuide()
    if g and g.steps[c.stepIndex]==s and E.CampaignJourney:Managed(g) then return g,c.stepIndex,c end
end
local function gamePoint(q)
    local f=C_QuestLog and C_QuestLog.GetNextWaypoint
    if not f or not q then return end
    local ok,m,x,y=pcall(f,q)
    if not ok then return end
    m,x,y=E.Plain(m),E.Plain(x),E.Plain(y)
    if type(m)=="number" and m>0 and m%1==0 and type(x)=="number" and type(y)=="number"
        and x>=0 and x<=1 and y>=0 and y<=1 and (x>0 or y>0) then return m,x,y end
end
-- Treat a replaced point as personal on later step changes too. A failed
-- map read cannot authorize an automatic overwrite.
function N:PreservePin(s)
    if not current(s) then return false end
    if E.MyPins and E.MyPins.target then return true end
    if not C_Map or not C_Map.GetUserWaypoint then return false end
    local ok,keep=pcall(function()
        local p=C_Map.GetUserWaypoint()
        if p==nil then return false end
        local own=E.lastNativeWaypoint
        if not own or not p.position then return true end
        return not (p.uiMapID==own.map and math.abs(p.position.x-own.x)<.000001
            and math.abs(p.position.y-own.y)<.000001)
    end)
    if ok and keep then E.lastNativeWaypoint=nil end
    return not ok or keep
end
function N:LivePoint(s)
    if not s or not s.gameWaypoint or not current(s) then return false end
    return true,gamePoint(s.questId)
end
local function check(s,g,i,c)
    if E.reviewGuide or E.saveBlocked or E.JourneyState:IsOnHold() then return "Check the saved step before travelling." end
    if E.ConnectedTrip and E.ConnectedTrip:RunHeld() then
        return "Campaign paused for a dungeon. Confirm the entrance or review your return in Journey."
    end
    local safety=E.ConnectedTrip and E.ConnectedTrip.safety
    if safety and safety.Escort and E.LevelingProfiles then
        local hold=safety:Escort(s,E.LevelingProfiles:Current())
        if hold then return hold end
    end
    local r=c.campaignRepair
    if r then
        local state,text=E.CampaignRecovery:State(r,g,i)
        if state~="active" then return text or "Review the saved return." end
        return
    end
    if s.questId then
        local b=E.CampaignIntelligence:Block(g,i)
        if b then return (E.CampaignEvidence and E.CampaignEvidence:AtGiver(g,i)) or b.text end
    end
    if s.manualEntrance or (s.floor and not s.gameWaypoint and not s.entrance) then return "Use the last verified landmark and the written approach. Confirm the entrance and floor." end
    if s.gameWaypoint and not gamePoint(s.questId) then
        return "Waiting for a valid quest location. Follow the log and landmarks."
    end
end
function N:Hold(s)
    local g,i,c=current(s)
    if not g then return end
    if self.checking then return "Review the current destination." end
    self.checking=true
    local ok,why=pcall(check,s,g,i,c)
    self.checking=nil
    if not ok then return "Destination unavailable. Check the quest log." end
    return why
end

-- Keep tracker advice aligned with the map even when a learned entrance
-- or an older travel hint exists. Personal pin and corpse guidance take priority.
local previous=E.GetTravelHint
function E:GetTravelHint(s)
    if not (self.MyPins and self.MyPins.target) and not (UnitIsDeadOrGhost and E.Plain(UnitIsDeadOrGhost("player"))) then
        local r=E.ConnectedTrip and E.ConnectedTrip.recovery
        if r and r.destination then
            local hint=r:Direction(r.destination)
            if hint then return hint end
        end
        local why=N:Hold(s)
        if why then return {kind="blocked",blocked=true,text=why} end
    end
    if previous then return previous(self,s) end
end
local function label(m,x,y)
    local name
    if C_Map and C_Map.GetMapInfo then
        local ok,v=pcall(C_Map.GetMapInfo,m)
        if ok and type(v)=="table" then name=E.Plain(v.name) end
    end
    return ("%s  %.1f, %.1f"):format(name or ("Map "..m),x*100,y*100)
end
function N:Location(s)
    if self:Hold(s) then return end
    local m,x,y=E:GetStepPoint(s)
    if m then return label(m,x,y) end
end
-- The travel engine supplies the *next* leg. Only report a distance when
-- both world positions refer to the same continent. Never infer arrival.
function N:Describe(s)
    local held=self:Hold(s)
    if held and not (E.MyPins and E.MyPins.target) then return held end
    local me=E.Travel and E.Travel:PlayerWorld()
    if not me then return "Position unavailable. Use landmarks until the map is reliable." end
    local t,kind,h=E:GetNavigationTarget(s,me.cont)
    local nextStop=type(h)=="table" and h.text
    if t and t.cont==me.cont then
        local d=math.sqrt((me.x-t.x)^2+(me.y-t.y)^2)
        return ("%s  /  %.0f yd"):format(nextStop or "Next stop",d)
    end
    return nextStop or (kind=="taxi" and "In transit. Check after landing." or "Check the approach before travel.")
end
E.ActivityPages.navigation=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local s,i,g=E:GetActiveStep()
    local c=AetherGuideCharDB
    if not c or not s or not g or not E.CampaignJourney:Managed(g) then
        row("Select a campaign objective to review.")
    elseif InCombatLockdown and InCombatLockdown() then row("Review the route outside combat.")
    else
        row(g.title.."  /  Step "..i)
        if c.campaignRepair then row("Saved return  /  Step "..c.campaignRepair.step) end
        if E.MyPins and E.MyPins.target then row("Personal pin active. Your campaign position is saved.") end
        if not (E.MyPins and E.MyPins.target) and N:PreservePin(s) then
            row("Native waypoint left unchanged. The guide arrow follows the campaign.")
        end
        local ok,text=pcall(N.Describe,N,s)
        row(ok and text or "Travel data unavailable. Check your map and the written approach.")
        local loc=N:Location(s)
        if loc then row("Destination  /  "..loc) end
        local hint=E.CampaignSources and E.CampaignSources:Hint(g,s)
        if hint then row(hint) end
        if s.warn then row("Warning  /  "..tostring(E.StudioDesk and E.StudioDesk.author and E.StudioDesk.author.Warning(s,E.LOCALE) or s.warn)) end
        if s.note and not c.campaignRepair and not E.CampaignAudit:Hidden() then row(s.note) end
        if s.questId and N:Hold(s) and not c.campaignRepair then
            row("Review quest requirements",function() E.CampaignRecovery:Open() end)
        end
        row("Refresh route",function() open("navigation") end)
    end
    row("Back to Journey",function() open("journey") end)
end

-- Invalidate only a waypoint still owned by the add-on. A log change may
-- withdraw advice, but must not silently start a new trip or overwrite a pin.
local function recheck()
    if E.saveBlocked or E.FoundationRecovery.closed or not AetherGuideCharDB then return end
    if InCombatLockdown and InCombatLockdown() then N.pending=true;return end
    N.pending=nil
    local s=E:GetActiveStep()
    if not current(s) then return end
    local own=E.lastNativeWaypoint
    if own then
        local m,x,y=E:GetStepPoint(s)
        if N:Hold(s) or m~=own.map or math.abs(x-own.x)>.00001 or math.abs(y-own.y)>.00001 then E:ClearOwnedWaypoint() end
    end
    local C=E.ConceptA
    if C and C.embedded=="navigation" and C:IsShown() and not C.inAction then C.embedRows=nil;C:Render() end
end
local later=E:Coalesce("campaignNavigation",recheck,.15,.6,"CampaignNavigation")
E:OnGameEvent("QUEST_LOG_UPDATE","CampaignNavigation",function()
    if E.lastNativeWaypoint or (E.ConceptA and E.ConceptA.embedded=="navigation") then later() end
end)
E:RegisterCallback("NAVIGATION_CONTEXT_CHANGED",function()
    if E.lastNativeWaypoint or (E.ConceptA and E.ConceptA.embedded=="navigation") then later() end
end)
E:OnGameEvent("PLAYER_REGEN_ENABLED","CampaignNavigation",function() if N.pending then later() end end)
E:RegisterCallback("STEP_CHANGED",function()
    if E.ConceptA and E.ConceptA.embedded=="navigation" then later() end
end)
