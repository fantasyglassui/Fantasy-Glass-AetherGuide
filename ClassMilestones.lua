-- Quest IDs and instructions follow the bundled class guides. Inventory
-- and partner information enrich guidance but never count as personal credit.
local E=AetherGuide
local M={}
E.ClassMilestones=M
local taming={
    [6061]="Adult Plainstrider", [6062]="Dire Mottled Boar",
    [6063]="Webwood Lurker", [6064]="Large Crag Boar",
}
local lessons={
    [5929]={"DRUID","Follow the path northwest from Nighthaven. Finish the entire conversation with the Great Bear Spirit."},
    [1861]={"MAGE","Fill Jennea's Flask at the waterfall on the west side of Mirror Lake. Return to the Wizard's Sanctum."},
    [2206]={"ROGUE","Use Stealth and Pick Pocket on the Defias Dockmaster for the Shipping Schedule. Avoid the campfire. Killing him gives no schedule."},
    [94373]={"SHAMAN","Collect two Frostmane Bear Pendants for Call of Earth. Check both in your quest log."},
    [1678]={"WARRIOR","Pull the nearby Frostmane trolls first. Defeat Vejrek at the western camp and collect his head."},
    [1599]={"WARLOCK","Gather three Feather Charms from Frostmane Novices southwest of Anvilmar. Watch for extra pulls in the cave."},
    [1470]={"WARLOCK","Gather three Rattlecage Skulls near the abandoned smithy at Deathknell."},
    [1485]={"WARLOCK","Gather six Vile Familiar Heads in the cave northeast of the Valley of Trials. Pull carefully."},
    [1688]={"WARLOCK","Clear nearby Defias at Brackwell Pumpkin Patch before taking Surena's choker."},
    [1689]={"WARLOCK","Start with full health and mana. Use the Bloodstone Choker at the circle below the Slaughtered Lamb. The summoned Voidwalker attacks immediately."},
}
local function cloth()
    local fn=C_Item and C_Item.GetItemCount or GetItemCount
    local ok,n=pcall(fn,2589,false)
    n=ok and tonumber(E.Plain(n))
    if not n or n<0 then return "Check your bags for 10 Linen Cloth before returning to the Turners." end
    if n<10 then return ("Linen Cloth  /  %d of 10 in bags. Gather %d more from humanoids."):format(n,10-n) end
    return "10 Linen Cloth in bags. Verify the quest log before handing in."
end
function M:Tip(s,p)
    if not s or s.action~="COMPLETE" or not E:IsStepApplicable(s) or E:IsQuestDone(s.questId) then return end
    local class=E.StepChecks.PlayerIdentity()
    local q=s.questId
    if taming[q] and class=="HUNTER" then
        return "Isolate a "..taming[q]..". Use Concussive Shot at range, then channel the Taming Rod for 10 seconds. Stand still while it attacks."
            ..(p.duo and " Ask your partner to hold attacks." or "")
    end
    if q==1644 and class=="PALADIN" then return cloth() end
    local lesson=lessons[q]
    if lesson and lesson[1]==class then return lesson[2] end
end

-- Extend a trip by one explicit prerequisite link only. Every hop preserves
-- the original campaign return record and needs a fresh player decision.
local function blocked()
    return E.publishingStep or E.saveBlocked or E.FoundationRecovery.closed or E:IsPaused()
        or E.reviewGuide or E.CampaignJourney.pending or (InCombatLockdown and InCombatLockdown())
end
function M:Options()
    local C=E.ClassProgression
    local r=C:Trip()
    if not r or not C:Finished() or blocked() then return {} end
    local g,source=E:GetActiveGuide(),E:GetGuide(r.id)
    local class,_,faction=E.StepChecks.PlayerIdentity()
    if not source or not g or g.class~=class or g.faction~=faction or g.kind~="class"
        or E.Branches:PathKey(source)~=r.branch or E.LevelingProfiles:Current().name~=r.profile then return {} end
    local upcoming={}
    for i=r.index,#source.steps do
        local s=source.steps[i]
        if s.questId and E:IsStepApplicable(s) then upcoming[s.questId]=true end
    end
    local options,seen={},{}
    local gate=1
    for i,s in ipairs(g.steps) do
        if s.action=="GRIND" then gate=tonumber(s.level) or gate end
        local q=s.questId
        if q and q~=r.quest and s.action=="ACCEPT" and s.pre and not seen[q] and not upcoming[q]
            and (UnitLevel("player") or 0)>=gate and E:IsStepApplicable(s) and not E:IsStepSkipped(g.id,i)
            and not E:IsQuestDone(q) and E.StepChecks.IsOnQuest(q)==false and not E.CampaignIntelligence:Block(g,i) then
            for _,prereq in ipairs(s.pre) do
                if prereq==r.quest then
                    seen[q]=true
                    local danger=self:Risk(g,q)
                    if not (E:IsHardcoreProfile() and danger) then
                        options[#options+1]={trip=r,parent=r.quest,quest=q,guide=g,index=i,identity=E:StableStepIdentity(s),
                            revision=E.JourneyState.revision,warning=danger}
                    end
                    break
                end
            end
        end
    end
    return options
end
function M:Risk(g,q)
    for _,s in ipairs(g.steps) do
        if s.questId==q and E:IsStepApplicable(s) then
            if s.warn then return tostring(s.warn) end
            if s.dungeon or s.elite or s.escort or s.timed or s.risk then return s.note or "Check class quest hazards." end
            if q==1689 then return "The summoned Voidwalker attacks. Prepare before using the choker." end
            if taming[q] then return "The beast attacks during the ten-second channel." end
        end
    end
end
function M:Continue(p)
    if not p or blocked() then return false end
    for _,v in ipairs(self:Options()) do
        if p.trip==v.trip and p.parent==v.parent and p.quest==v.quest and p.guide==v.guide
            and p.index==v.index and p.identity==v.identity and p.revision==v.revision and p.warning==v.warning then
            v.trip.quest=v.quest
            if E:SelectGuide(v.guide.id,v.index) then return true end
            v.trip.quest=v.parent
            return false
        end
    end
    return false
end
function M:Rows(row,action)
    for _,v in ipairs(self:Options()) do
        local p=v
        row("Unlocked  /  #"..v.quest.."  /  "..v.guide.steps[v.index].note)
        if v.warning then row("Warning  /  "..v.warning) end
        row("Continue this trip and keep step "..v.trip.index.." saved",action(function()
            if not self:Continue(p) then E:Print(E.L["Review the class quest again."]) end
        end))
    end
end
