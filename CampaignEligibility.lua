-- Campaign 5. Only verified built-in rules affect applicability. The XP
-- snapshot alone cannot decide which side can pick up a quest.
local E=AetherGuide
local F={}
E.CampaignEligibility=F
local A=E.CampaignAudit
-- Checked by the package audit against QuestFacts.questLinks and the authored
-- campaign. Keeping three side codes here avoids loading QuestFacts on login.
local documented={[26]="H",[27]="A",[5882]="H"}
local parents={[1705]=1700,[1706]=1700,[1708]=1704,[1709]=1704,[1710]=1703,[1711]=1703}
local pairsByQuest={[4962]=4963,[4963]=4962,[4964]=4975,[4975]=4964,
    [4487]=4488,[4488]=4487,[8419]=8420,[8420]=8419}
local rules=setmetatable({},{__mode="k"})
local function register(g)
    if not g or g.imported or not g.id:match("^campaign_") then return end
    if g.id=="campaign_alliance_duskwood_20_30" then
        local race={}
        for _,s in ipairs(g.steps) do
            if s.action=="ACCEPT" and s.class=="WARRIOR" and s.race then race[s.questId]=s.race end
        end
        for _,s in ipairs(g.steps) do
            local root=parents[s.questId]
            if root and race[root] and s.class=="WARRIOR" then
                rules[s]={root=root,gate={race=race[root]},previous=s.questId==1706 and 1705
                    or s.questId==1709 and 1708 or s.questId==1711 and 1710 or nil}
            end
        end
    end
    if not (g.id:find("_scarlet_",1,true) or g.id:find("_endgame_",1,true)) then return end
    local opposite={}
    for _,s in ipairs(g.steps) do
        local q=s.questId
        if s.class=="WARLOCK" and s.action=="ACCEPT" and pairsByQuest[q] then
            for _,other in ipairs(s.excl or {}) do if other==pairsByQuest[q] then opposite[q]=other end end
        end
    end
    for _,s in ipairs(g.steps) do
        local other=opposite[s.questId]
        if other and opposite[other]==s.questId and s.class=="WARLOCK" then rules[s]={other=other} end
    end
end
E:RegisterCallback("GUIDE_REGISTERED",register)
function F:Dynamic(s) return rules[s]~=nil end
function F:Allows(s)
    local r=rules[s]
    if not r then return true end
    if r.other then
        return A:Evidence(r.other)~="done" or A:Evidence(s.questId)~="open"
    end
    if E:IsStepApplicable(r.gate) then return true end
    -- Preserve out-of-order pickups and a different armor path evidenced by
    -- this character. The original class filter is always checked first.
    local function personal(q)
        if not q then return false end
        local state=A:Evidence(q)
        return state~="open" and state~="verify"
    end
    return personal(s.questId) or personal(r.root) or personal(r.previous)
end
function F:Conflict(q,side)
    local ref
    if E.QuestReferenceValue then ref=E.QuestReferenceValue(q)
    elseif E.GuideQuestReference then ref=E.GuideQuestReference[q] end
    local flag=documented[q] or (ref and ref:match("^%d+|([^|]*)|"))
    if not flag and E.GuideQuality and E.GuideQuality.Reference then
        local r=E.GuideQuality:Reference(q)
        flag=r and r.side
    end
    return (flag=="H" and side=="Alliance") or (flag=="A" and side=="Horde")
end
function F:Review(g,s)
    if not g or not s or not s.questId then return false end
    local _,_,side=E.StepChecks.PlayerIdentity()
    if side and g.faction and g.faction~="Both" and side~=g.faction then return true end
    if not self:Conflict(s.questId,g.faction) then return false end
    local state=A:Evidence(s.questId)
    return state=="open" or state=="verify"
end
function F:Carry(row,g)
    if not g or g.id:match("^starter_") then return end
    local q=g.faction=="Alliance" and 94946 or g.faction=="Horde" and 95349
    if not q then return end
    local state=A:Evidence(q)
    if state=="held" or state=="ready" then
        row("Zephras Isle  /  #"..q.." is still in your log. Check the off-island hand-in with the game map.")
    end
end
