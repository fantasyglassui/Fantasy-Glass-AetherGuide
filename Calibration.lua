-- Optional development telemetry; passive and explicitly started by the player.
-- Add AetherGuideCalibrationDB to SavedVariables and load this file after Core.lua.
local active, frame, fpsTicker
local function sampleFPS(session)
    if active ~= session or type(GetFramerate) ~= "function" then return end
    local fps = GetFramerate()
    if type(fps) ~= "number" or fps ~= fps or fps <= 0 or fps == math.huge then return end
    local t = session.frameRate
    t.count = t.count + 1
    t.total = t.total + fps
    t.low = t.low and math.min(t.low, fps) or fps
end

local function finishFPS()
    if fpsTicker then fpsTicker:Cancel(); fpsTicker = nil end
end
local function db()
    AetherGuideCalibrationDB = AetherGuideCalibrationDB or {schema=1,sessions={}}
    return AetherGuideCalibrationDB
end
local function sample(kind, note)
    if not active or #active.samples >= 10000 then return end
    local map,x,y
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        map=C_Map.GetBestMapForUnit('player')
        local pos=map and C_Map.GetPlayerMapPosition(map,'player')
        if pos then x,y=pos:GetXY() end
    end
    local e={t=GetTime()-active.started,kind=kind,level=UnitLevel('player'),xp=AetherGuide.Plain(UnitXP('player')),xpMax=AetherGuide.Plain(UnitXPMax('player')),map=map,x=x,y=y,note=note}
    -- Attribute samples to the currently selected guide only. Step-change
    -- boundaries prevent attributing elapsed time across guide switches.
    local E=AetherGuide
    local _,idx,g=E:GetActiveStep()
    if g and idx then e.guideId=g.id;e.stepIndex=idx end
    if kind=='npc' and AetherGuide.Plain(UnitExists('target')) and not AetherGuide.Plain(UnitIsPlayer('target')) then
        local P=AetherGuide.Plain
        local guid=P(UnitGUID('target')) or ''
        e.npcId=tonumber(guid:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-'))
        e.npcName=P(UnitName('target'));e.npcLevel=P(UnitLevel('target'));e.classification=P(UnitClassification('target'))
        -- map position is the player's observation location, NOT the NPC's exact spawn.
    end
    active.samples[#active.samples+1]=e
end
local function report(session)
    local perf = session and session.performance
    local rate = session and session.frameRate
    if rate and rate.count > 0 then
        AetherGuide.Out(AetherGuide.L["Client FPS: %d samples, %.1f average, %.1f lowest sample."]:format(
            rate.count, rate.total / rate.count, rate.low))
    end
    if not perf or perf.calls == 0 then
        AetherGuide.Out(AetherGuide.L["No guide evaluation timings recorded."])
        return
    end
    AetherGuide.Out(AetherGuide.L["Guide evaluations: %d calls, %.2f ms average, %.2f ms maximum."]:format(
        perf.calls, perf.totalMs / perf.calls, perf.maxMs))
end
local function stop()
    if active then finishFPS();sample('stop');active.complete=true;AetherGuide.calibrationPerformance=nil;report(active);active=nil;AetherGuide.Out('AetherGuide calibration stopped. Reload UI to flush SavedVariables.') end
end
SLASH_AETHERGUIDECALIBRATION1='/agcal'
SlashCmdList.AETHERGUIDECALIBRATION=function(msg)
    local cmd,note=msg:match('^(%S*)%s*(.-)$')
    if cmd=='start' then
        if active then AetherGuide.Out('Calibration already active.');return end
        local d=db();if #d.sessions>=50 then AetherGuide.Out('Export/back up and clear old sessions before starting.');return end
        local build=select(2,GetBuildInfo())
        active={build=build,started=GetTime(),complete=false,samples={},frameRate={count=0,total=0},performance={calls=0,totalMs=0,maxMs=0}}
        AetherGuide.calibrationPerformance=active.performance
        local session = active
        sampleFPS(session)
        if GetFramerate and C_Timer and C_Timer.NewTicker then
            fpsTicker = C_Timer.NewTicker(5, function() sampleFPS(session) end)
        end
        d.sessions[#d.sessions+1]=active;sample('start');AetherGuide.Out('Calibration active. Play normally; /agcal stop when finished.')
    elseif cmd=='stop' then stop()
    elseif cmd=='perf' then
        local sessions=db().sessions
        report(active or sessions[#sessions])
    elseif cmd=='mark' or cmd=='npc' then sample(cmd,note)
    else AetherGuide.Out('/agcal start | stop | perf | mark NOTE | npc NOTE') end
end
AetherGuide:RegisterCallback('STEP_CHANGED',function() if active then sample('guide-step') end end)
frame=CreateFrame('Frame');AetherGuide.SafeRegister(frame, 'PLAYER_XP_UPDATE');AetherGuide.SafeRegister(frame, 'PLAYER_LEVEL_UP');AetherGuide.SafeRegister(frame, 'PLAYER_LOGOUT')
frame:SetScript('OnEvent',function(_,event)
    if event=='PLAYER_LOGOUT' then if active then finishFPS();sample('logout');active.complete=false;AetherGuide.calibrationPerformance=nil;active=nil end;return end
    if not active then return end
    if C_Timer and C_Timer.After then local session=active;C_Timer.After(0.1,function() if active==session then sample(event) end end) else sample(event) end
end)
