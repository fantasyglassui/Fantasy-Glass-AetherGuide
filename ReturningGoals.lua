-- Private progress only. No subscriptions, packets, mail or automatic play.
local E=AetherGuide
local T,P=E.ConnectedTrip,E.JourneyGoals
local A=P.agenda
local function currentRank()
    if not UnitPVPRank or not GetPVPRankInfo then return end
    local ok,id=pcall(UnitPVPRank,"player")
    id=ok and E.Plain(id)
    if not A.int(id,0,255) then return end
    local read,_,n=pcall(GetPVPRankInfo,id)
    n=read and E.Plain(n)
    if A.int(n,0,14) then return n end
end
function A:Rank(x)
    local n=currentRank()
    if not n then return "Check personal rank. No current reading." end
    return "Observed rank "..n.." of "..x.target,n>=x.target
end
function A.validReturn(s)
    if s.reviewed~=nil and not A.int(s.reviewed,0,9999999999) then return false end
    if s.ranks==nil then return true end
    if type(s.ranks)~="table" or #s.ranks>12 then return false end
    for _,x in ipairs(s.ranks) do
        if type(x)~="table" or not A.int(x.rank,0,14) or not A.int(x.at,0,9999999999) then return false end
    end
    return true
end
function A:Sample()
    local s,n=self:State(),currentRank()
    if not s or not n then return false end
    local list=s.ranks or {}
    if list[1] and list[1].rank==n then return false end
    table.insert(list,1,{rank=n,at=E.Now()})
    list[13]=nil
    s.ranks=list
    return self:Save(s)
end
function A.commands.rank(text)
    local n=tonumber(text)
    if A.int(n,1,14) and P:Preview({kind="rank",name="Reach rank "..n,target=n}) then return "planReview" end
end
function A.commands.pvp() return "pvpGoals" end
function A.commands.returning() return "longReturn" end
function A.commands.supplies() return "supplyPlan" end
function A:Battleground()
    local side=P.Side()
    if not side or not T:Available() then return end
    local q=side=="Alliance" and 8114 or 8121
    local id="bg_"..side:lower().."_quests_60_60"
    E:EnsureGuideLoaded(id)
    local g=E:GetGuide(id)
    local state=E.CampaignAudit:Evidence(q)
    local action=state=="ready" and "TURNIN" or state=="held" and "COMPLETE" or state=="open" and "ACCEPT"
    for _,step in ipairs(g and g.steps or {}) do
        if step.questId==q then
            if not action or E.CampaignAudit:Hidden() then return q end
            if step.action==action then return q,step.note end
        end
    end
end
local function ago(at)
    local d=E.Now()-at
    if d<0 then return "Check date" end
    if d<86400 then return "Within a day" end
    return math.floor(d/86400).." days ago"
end
E.ActivityPages.pvpGoals=function(_,rows,open)
    local s,row,act,go,input=A:Page(rows,open,"pvpGoals")
    if not s then return end
    local profile=E.LevelingProfiles:Current()
    row("Current profile   /   "..profile.name)
    if profile.hardcore then row("Hardcore   /   Check realm rules. No match or travel suggested.")
    else
        row("Arathi Basin practice   /   Defend a flag and watch both approaches.",act(function()
            if not E.LevelingProfiles:Hardcore() and P:Preview({kind="practice",name="Defend a flag in Arathi Basin"}) then return "planReview" end
        end))
        row("Stay near the flag. Call the location and number of attackers before chasing.")
        local q,note=A:Battleground()
        if q then
            row("Your faction   /   #"..q.."   /   "..P:Quest(q),act(function()
                if A:Battleground()==q and P:Preview({kind="quest",id=q,name="Arathi Basin #"..q}) then return "planReview" end
            end))
            if note then row(note) end
        else row("Check faction and Battlegrounds content.") end
    end
    row("Standing and eligible activities",go("tripStanding"))
    row("/ag plans rank TARGET   /   Select a personal rank from 1 to 14",input("rank"))
    local n=currentRank()
    if n then
        row("Observed rank "..n.."   /   Save this change",act(function() A:Sample() end))
    else row("Rank unavailable. Previous readings retained.") end
    for _,x in ipairs(s.ranks or {}) do row(ago(x.at).."   /   Rank "..x.rank) end
    row("Practice, rank and hand-in credit are independent. No projected rank date.")
end

-- One explicitly enabled account request. Review source, destination,
-- quantity and observed inventory change on the respective characters.
local function me()
    local key,_,realm=E.Packs.CharacterKey()
    local side=P.Side()
    if side and A.clean(key,120) and A.clean(realm,70) then return key,realm,side end
end
local function valid(r)
    if type(r)~="table" or not A.clean(r.sender,120) or not A.clean(r.recipient,120) or r.sender==r.recipient
        or not A.clean(r.realm,70) or not A.clean(r.side,10) or not A.int(r.id,1,9999999)
        or not A.int(r.n,1,9999) or not A.int(r.before,0,999999) or not A.int(r.at,0,9999999999) then return false end
    if r.state=="requested" then return true end
    return A.int(r.stock,r.n,999999) and (r.state=="prepared" or r.state=="sent" or r.state=="received")
end
function A:Dispatch()
    if not self:State() or not AetherGuideDB then return end
    local d=AetherGuideDB.supplyDispatch
    if d==nil then return {rev=0} end
    if type(d)=="table" and A.int(d.rev,1,99999998) and (d.request==nil or valid(d.request)) then return d end
end
local function store(d)
    d.rev=d.rev+1
    AetherGuideDB.supplyDispatch=d
    E:FireEvent("PLANS_CHANGED")
    return true
end
function A:PrivateToggle()
    local d=self:Dispatch()
    if not d then return false end
    d.enabled=not d.enabled
    return store(d)
end
local function holder(key,id,realm,side)
    local all=AetherGuideDB.profChars
    local h=type(all)=="table" and all[key]
    if type(h)~="table" or h.realm~=realm or h.faction~=side or type(h.bags)~="table"
        or not A.int(h.time,1,9999999999) or not A.int(h.bags[id],1,999999) then return end
    return h.bags[id],h.time
end
function A:Request(sender,id,n)
    local d=self:Dispatch()
    if not d or not d.enabled or d.request then return false end
    local key,realm,side=me()
    if not key or sender==key or not self.clean(sender,120) or not self.int(id,1,9999999) or not self.int(n,1,9999) then return false end
    local stock=holder(sender,id,realm,side)
    local before=E.CampaignReadiness.Carried(id)
    if not stock or stock<n or not before then return false end
    d.request={sender=sender,recipient=key,id=id,n=n,realm=realm,side=side,before=before,state="requested",at=E.Now()}
    return store(d)
end
function A:Match(r,op)
    local d=self:Dispatch()
    if not d or not d.enabled or not r or d.request~=r then return false end
    local key,realm,side=me()
    if r.realm~=realm or r.side~=side or not key then return false end
    local free,stock=T.standing.Available(r.id)
    if op=="clear" and key==r.recipient then d.request=nil
    elseif op=="prepare" and r.state=="requested" and key==r.sender and free and free>=r.n then
        r.stock,r.state=stock,"prepared"
    elseif op=="sent" and r.state=="prepared" and key==r.sender and stock and stock==r.stock-r.n then
        r.state="sent"
    elseif op=="received" and r.state=="sent" and key==r.recipient and stock and stock==r.before+r.n then
        r.state="received"
    else return false end
    return store(d)
end
E.ActivityPages.supplyPlan=function(_,rows,open)
    local s,row,act,go,input=A:Page(rows,open,"supplyPlan")
    if not s then return end
    local d=A:Dispatch()
    if not d then row("Check account data. Prior request retained.");return end
    local rev=d.rev
    local function change(fn)
        return act(function()
            local fresh=A:Dispatch()
            if not fresh or fresh.rev~=rev or not fn() then E:Print(E.L["Review the request, reserved items and exact bag change."]) end
        end)
    end
    row(d.enabled and "Hide account supplies and pause matching" or "Show last known supplies on this account",change(function() return A:PrivateToggle() end))
    row("Only unreserved items here are usable. Send and receive in game yourself.")
    local key,realm,side=me()
    local r=d.enabled and d.request
    if r and key and r.realm==realm and r.side==side and (key==r.sender or key==r.recipient) then
        row(r.sender.." to "..r.recipient.."   /   "..r.n.." x "..T.craft.Name(r.id).."   /   "..r.state)
        local free,n=T.standing.Available(r.id)
        row(free and n.." in bags   /   "..free.." unreserved" or "Check current inventory.")
        local function match(op) return change(function() return A:Match(r,op) end) end
        if key==r.sender then
            if r.state=="requested" then row("Check unreserved quantity before sending",match("prepare"))
            elseif r.state=="prepared" then row("Confirm I sent the exact stack to "..r.recipient,match("sent")) end
        else
            if r.state=="sent" then row("Confirm I collected this exact delivery",match("received")) end
            row("Review clearing this local request",act(function() A.clearing=r end))
            if A.clearing==r then row("Clear request only",match("clear")) end
        end
    elseif r then row("A request is pending on another character.") end
    local ids={[13446]=true}
    for _,x in ipairs(s.needs or {}) do ids[x.id]=true end
    for _,x in ipairs(P:Book().list) do
        if x.kind=="item" and (x.state=="primary" or x.state=="saved") then ids[x.id]=true end
    end
    for id in pairs(ids) do
        local free=T.standing.Available(id)
        row(T.craft.Name(id).."   /   "..(free and free.." ready here" or "Check bags"))
        local all=AetherGuideDB.profChars
        if d.enabled and key and not r and type(all)=="table" then
            for who in pairs(all) do
                local n,at=holder(who,id,realm,side)
                if n and who~=key and A.clean(who,120) then
                    local sender,item=who,id
                    row(who.." last held "..n.."   /   "..ago(at).."   /   Request one locally",change(function() return A:Request(sender,item,1) end))
                end
            end
        end
    end
    if d.enabled and not r then row("/ag plans request ITEM COUNT CHARACTER-REALM",input("request")) end
    row("Back to outing",go("outing"))
end
function A.commands.request(text)
    local id,n,key=text:match("^(%d+) +(%d+) +(.+)$")
    if A:Request(key,tonumber(id),tonumber(n)) then return "supplyPlan" end
end
function A:Links(row,go)
    row("Commitments and reset history",go("agenda"))
    row("Raid access and attunements",go("accessPlan"))
    row("Shared outing and costs",go("outing"))
    row("Battlegrounds and personal rank",go("pvpGoals"))
    local s=self:State()
    local back=s and s.reviewed and E.Now()-s.reviewed>=28*86400
    row(back and "Review changes since your last visit" or "Return review and private supplies",go("longReturn"))
end
E.ActivityPages.longReturn=function(_,rows,open)
    local s,row,act,go=A:Page(rows,open,"longReturn")
    if not s then return end
    local book,main=P:Book()
    if main then
        local text=P:Evidence(main)
        row(main.name.."   /   "..text,act(function()
            if P:Preview(main) then return "planReview" end
        end))
    else row("No primary selected. Choose when ready.",go("plans")) end
    local step,i,g=E:GetActiveStep()
    if step and g then row("Retained   /   "..g.title.."   /   Step "..i,go("journey")) end
    if s.reviewed then row("Last review   /   "..ago(s.reviewed)) end
    if s.meeting then row(A:Status(s.meeting),go("agenda")) end
    if s.raid or P.raids:Current() then row("Check lockout and visit history",go("raidVisits")) end
    if s.outing and not E:GetGuide(s.outing.id) then row("Check saved outing content. Plan retained.",go("outing")) end
    for _,x in ipairs(book.list) do
        if x.state=="done" then row(x.name.."   /   "..x.proof)
        elseif x.kind=="intro" and not P:Introduction() then row("Fresh 60 unavailable. Restore Endgame content to continue.") end
    end
    row("Private supplies and transfers",go("supplyPlan"))
    row("Review complete   /   Keep chapter and primary",act(function()
        s.reviewed=E.Now()
        A:Save(s)
        return "plans"
    end))
end
