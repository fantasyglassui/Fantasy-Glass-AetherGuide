-- Supplemental facts from the bundled AllTheThings contributor snapshot
-- (MIT, see AetherGuide_Content/THIRD_PARTY_NOTICES.txt). Verification
-- compares these facts against campaign/tools/data/att_world.json.
-- None of these records are registered as guides or added to a route.
local E=AetherGuide
local S={}
E.CampaignSources=S
-- title, giver, map, x, y, minimum level, prerequisite, risk, side
local facts={
    [96209]={"The Ancient, Orokai","Dendrite Starblaze",1450,56.2,30.4,54,92612},
    [95006]={"Stolen Power","Orokai",1450,41.0,43.6,54,96209},
    [93404]={"Rot and Regret","Woodwyrd",2652,69.4,71.8,35,93594,"Maraudon is a dungeon. Confirm the group and entrance first."},
    [93604]={"Agamaggan's Blood","Kog'thug the Brave <Nomadic Bristleback Chief>",2652,72.6,31.4,35,93601,"Razorfen Downs is a dungeon. Review the group, entrance and return."},
    [95601]={"The Purple Ones","Twilight Brute",nil,nil,nil,36,nil,"Riverglades. No confirmed pickup coordinates. Check your log before travel.","Horde"},
    [97328]={"Anything of Value",nil,1434,31.4,12.8,30},
    [97329]={"Where's the Key?","Zimmix Sputterspark",1434,23.4,12.6,30},
    [97331]={"Zimmix's Great Escape","Zimmix Sputterspark",1434,23.4,12.6,30,97329,"Escort. Check the route and prepare before starting."},
}
local checks={
    [95417]={"Horde",260931,"Clubtoe",2548},
    [95601]={"Horde",261208,"Twilight Brute",2548},
    [97332]={"Alliance",4631,"Wharfmaster Lozgil",1434},
    [92551]={"Horde",252172,"Danarii Bellowveil",2521},
    [95793]={"Horde",249052,"Witherbeard",2482},
    [96833]={"Horde",266803,"Quintus Wainworth",2482},
    [90865]={"Alliance",264089,"Eluneth",2482},
}
function S:Lookup(q,side)
    local f=facts[q]
    if not f or (f[9] and f[9]~=side) then return end
    local pickup={questId=q,action="ACCEPT",zoneMapId=f[3],x=f[4],y=f[5],minLevel=f[6],
        pre=f[7] and {f[7]} or nil,warn=f[8],faction=f[9],
        note=f[1]..(f[2] and ("  /  Check with "..f[2]..".") or "  /  Check this location for a quest starter.")}
    local g={id="campaign_source_"..q,title=f[1],faction=side,steps={pickup,
        {questId=q,action="COMPLETE",gameWaypoint=true,note=f[1].."  /  Follow the current quest log objectives."},
        {questId=q,action="TURNIN",gameWaypoint=true,note=f[1].."  /  Confirm the hand-in destination in your log."}}}
    return {g=g,i=1,s=pickup}
end
-- A live giver must offer this exact quest. Neither proximity, an NPC name,
-- an absent faction field nor a matching offer counts as a personal pickup.
function S:Offer(q)
    if E.CampaignEvidence and E.CampaignEvidence.targets[q] then return E.CampaignEvidence:Exact(q) end
    local r=checks[q]
    if not r or not UnitGUID or not C_GossipInfo or not C_GossipInfo.GetAvailableQuests then return false end
    local ok,guid=pcall(UnitGUID,"npc")
    guid=ok and E.Plain(guid)
    if type(guid)~="string" or tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))~=r[2] then return false end
    local read,list=pcall(C_GossipInfo.GetAvailableQuests)
    if not read or type(list)~="table" then return false end
    for _,v in ipairs(list) do
        if type(v)=="table" and E.Plain(v.questID)==q then return true end
    end
    return false
end
-- Two different quests called The Purple Ones. The published sources
-- disagree on their order. Never introduce an edge back into the same chain.
-- A current exact offer can be inspected, but only the log advances the leg.
function S:RiverLead(g,side)
    if side~="Horde" or g.id~="campaign_horde_riverglades_37_42" then return end
    local A=E.CampaignAudit
    local state=A:Evidence(95417)
    local action,text
    if state=="open" and A:Evidence(94727)=="done" and self:Offer(95417) and not self:Offer(95601) then
        local idx=E.StepChecks.FirstAccept(g,95417)
        if not idx or E:IsStepSkipped(g.id,idx) or not E:IsStepApplicable(g.steps[idx]) then return end
        action="ACCEPT"
        text="Clubtoe offers The Purple Ones #95417 here. Check this earlier pickup before #95601. Accept in game."
    elseif state=="held" or state=="ready" then
        action=state=="ready" and "TURNIN" or "COMPLETE"
        text="Your log has The Purple Ones #95417. Follow it to Twilight Brute, then check for #95601."
    else return end
    local t={questId=95417,action=action,note=text}
    return {g={id="campaign_source_95417",faction=side,steps={t}},i=1,s=t},text
end
function S:Hint(g,s)
    if not g or not s or not s.questId or E.CampaignAudit:Hidden() then return end
    local q=s.questId
    if q==90865 and g.faction=="Alliance" then
        return "Check Eyes of the Watchers #90865 directly with Eluneth. The Western Post #91881 is the Alliance version. Neither version alone proves eligibility."
    elseif q==97332 then
        return "Verify #97328 and escort #97331 separately before checking #97332 with Wharfmaster Lozgil."
    elseif q==95417 or q==95424 or q==95425 or q==95183 or q==94972 then
        return "The Purple Ones has two IDs. Check Clubtoe for #95417, Twilight Brute for #95601 and Sickening Lights #95602 before #95427."
    elseif q==90647 then
        return "Verify all three hand-ins for #90647. Check #92317, #92335 and #92500 in your own history."
    elseif q==93606 then
        return "Check the Maraudon and Razorfen Downs hand-ins before returning to #93606. Confirm #93604 with the group."
    elseif q==873 or q==874 then
        return "For Echeyakee #881 follow the live objective. Verify the hand-in before resuming the Skyseer chain."
    elseif (q==92551 or q==95793 or q==96833) and g.faction=="Horde" then
        return "Confirm this exact Horde pickup with "..checks[q][3]..". Alliance history cannot confirm it."
    end
end
function S:Verify(g,s,b,side)
    local q=s.questId
    local rule=checks[q]
    if not rule or rule[1]~=side or s.zoneMapId~=rule[4] or s.action~="ACCEPT"
        or not E:IsStepApplicable(s) or E.CampaignAudit:Evidence(q)~="open" then return end
    if q==90865 then
        if b.code~="unknown" or b.quest~=94782 then return end
    elseif b.code~="faction" then return end
    local why=q==90865 and "Check Eluneth on Alliance. Do not travel for the Horde pickup #94782."
        or "The route and XP reference disagree about your faction."
    local offered=self:Offer(q)
    local text=why.." "..(offered and "The giver currently offers this quest. Confirm pickup in game."
        or ("Check #"..q.." with "..rule[3].." on map "..rule[4].."."))
    local t={questId=q,action="ACCEPT",note=text}
    return {g={id="campaign_source_"..q,faction=side,steps={t}},i=1,s=t},text
end
function S:Known(id,q,side)
    local f=facts[q]
    local known=E.CampaignEvidence and E.CampaignEvidence.targets[q] and E.CampaignField
    if known and id=="campaign_source_"..q then
        for name,steps in pairs(known.cases) do
            if name:find("_"..side:lower().."_",1,true) then
                for _,target in pairs(steps) do if q==target then return true end end
            end
        end
    end
    return id=="campaign_source_"..q and ((f and (not f[9] or f[9]==side)) or (checks[q] and checks[q][1]==side))
end
