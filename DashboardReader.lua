-- Written and spoken summaries are made from the same current objective.
-- Never queue a reading to replay after a loading screen, dialogue or fight.
local E=AetherGuide
local D,C,S,T,L=E.RemasterStyle,E.ConceptA,E.Speech,E.ConnectedTrip,E.L
function S:Supported()
    return (type(TextToSpeech_Speak)=="function" and type(TextToSpeech_GetSelectedVoice)=="function"
        and Enum and Enum.TtsVoiceType~=nil) or (C_VoiceChat and type(C_VoiceChat.SpeakText)=="function") or false
end
function S:Stop()
    if self.playing and C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
    self.playing=nil
end
local function private()
    return E:GetSetting("streamerMode")==true or E:GetSetting("storyPreview")=="hidden"
end
local function clean(text,step)
    text=S.Plain(text)
    if T.expedition then text=T.expedition:Safe(text,step) end
    return text and text~="" and S.Shorten(text)
end
-- A display refresh can inspect a response. It must never send, revoke
-- or accept one, even when a party member goes offline during a preview.
function D:PartnerStatus()
    local safety,p=T.safety,T.partner.plan
    if safety.hold then
        if safety.hold=="Party connection changed. Agree on a new meeting point." then
            return L["Partner status unknown"].."   /   "..L["Wait for your partner"]
        end
        return safety.hold
    end
    if not p or p.state~="agreed" or not (p.localReady or p.remoteReady) then return end
    local q=p.localReady or p.remoteReady
    if not T.partner:ReadyHere(p,q) then return L["Partner status unknown"] end
    local why=safety:Assess(q)
    if why then return why end
    if p.remoteReady==p.localReady then return L["Both ready"].."   /   #"..p.localReady,true end
    return (p.localReady and L["Wait for your partner"].."   /   " or "")..L["1 of 2 ready"]
end
function D:Warning(step,x)
    local status,ready=self:PartnerStatus()
    if status and not ready then return status end
    if x then return x.warning end
    if not step then return end
    local stop=T.safety:Escort(step,E.LevelingProfiles:Current())
    if stop then return stop end
    if step.manualEntrance or step.floor and not step.gameWaypoint and not step.entrance then
        return L["Check the cave floor. Follow the written directions."]
    end
    if type(step.warn)=="string" and step.warn~="" then return step.warn end
    if C.glassTrackerLayout and C.glassTrackerLayout.objective==step then
        return C.glassTrackerLayout.warnings[1]
    end
end
function D:Reading(mode)
    if mode=="focus" then return self:Focused() end
    local step=E:GetActiveStep()
    local x=E.TrackerFocus:Read()
    local warning=self:Warning(step,x)
    local limited=private()
    if step and (step.secret or step.spoiler or step.kind=="story") and E:GetSetting("mapSecrets")==false then limited=true end
    if warning and limited then warning=L["Review the warning first."] end
    if mode=="warning" then return clean(warning or L["No warning"]) end
    local lines={}
    if warning and self:Value("warnings")~=false then lines[1]=warning end
    if x then
        lines[#lines+1]=limited and L["Journey"] or x.title
        if x.ready and x.need then lines[#lines+1]=x.ready.." / "..x.need end
        lines[#lines+1]=limited and L["Back"] or x.back
    elseif step then
        local title=limited and L["Journey"] or C.GlassDescribe(step)
        lines[#lines+1]=T.expedition:Safe(title,step)
        if not warning and not limited and self:Value("directions")~=false and not E:IsPaused()
            and not step.secret and not step.spoiler and step.kind~="story" then
            -- Only authored map text. Do not read the last cached bearing.
            local zone,coordinates=S.Place(step)
            if zone then lines[#lines+1]=zone end
            if coordinates then lines[#lines+1]=coordinates end
        end
    end
    return clean(table.concat(lines,". "))
end
function D:Focused(selected)
    if private() then return L["Focus"] end
    if not selected and C:IsShown() then
        for _,item in ipairs(C:FocusList()) do
            if item.region==C.focusRegion and item.label==C.focusLabel then selected=item;break end
        end
    end
    if not selected or not selected.region then return end
    local r=selected.region
    local label=selected.label or (r.label and r.label:GetText()) or L["Focus"]
    if selected.edit then return L["Focus"] end
    local text=label
    if r.kind and r.kind:find("Selected") then text=text.."   /   "..L["On"] end
    if r.IsEnabled and r:IsEnabled()==false then text=text.."   /   "..L["Unavailable"] end
    if type(r.tip)=="string" and r.tip~=label then text=text.."   /   "..r.tip end
    return clean(text)
end
function D:SpeakText(text,automatic)
    S:Stop()
    if not text then return false end
    if not automatic then E:Print(text) end
    if self:Value("quiet") or C.U.Fighting() or E.saveBlocked then return false end
    if automatic and (E.InCutscene and E:InCutscene() or GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        or GossipFrame and GossipFrame:IsShown() or QuestFrame and QuestFrame:IsShown()) then return false end
    if S:Supported() and S:Say(text) then S.playing=true;return true end
    if not self.voiceNotice then self.voiceNotice=true;E:Print(L["this game client has no text-to-speech, so steps can't be read aloud."]) end
    return false
end
function D:Announce(mode,automatic)
    return self:SpeakText(self:Reading(mode),automatic)
end
function D:DescribeFocus(item)
    local text=self:Focused(item)
    if text then
        if E:GetSetting("speakSteps") then self:SpeakText(text,false) else E:Print(text) end
    end
end
E:RegisterCallback("TRIP_PARTNER_CHANGED",function() S:Stop() end)
for _,event in ipairs({"ZONE_CHANGED","ZONE_CHANGED_INDOORS","ZONE_CHANGED_NEW_AREA","PLAYER_LEAVING_WORLD",
    "PLAYER_REGEN_DISABLED","GOSSIP_SHOW","QUEST_DETAIL"}) do
    E:OnGameEvent(event,"DashboardReader",function() S:Stop() end)
end
E:RegisterCallback("SETTING_CHANGED",function(key)
    if key=="speakSteps" or key=="mapSecrets" or key=="streamerMode" or key=="storyPreview" then S:Stop() end
end)
