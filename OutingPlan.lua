-- Group plans never write campaign progress, award access or move money.
local E=AetherGuide
local T,P=E.ConnectedTrip,E.JourneyGoals
local A=P.agenda
local function review(x,open)
    return function() if P:Preview(x) then open("planReview") end end
end
local function quest(q) return {kind="quest",id=q,name="Quest #"..q} end
local function item(id) return {kind="item",name=T.craft.Name(id),id=id,target=1} end
local function worn(id)
    if not GetInventoryItemID then return end
    for slot=1,19 do
        local ok,n=pcall(GetInventoryItemID,"player",slot)
        if not ok then return end
        if E.Plain(n)==id then return true end
    end
    return false
end
function A:Progress(x)
    if x.kind=="rank" then return self:Rank(x) end
    local yes=worn(x.id)
    if yes==nil then return "Check equipped items." end
    if yes then return "Equipped #"..x.id,true end
    return "Equip #"..x.id.." to confirm."
end
local function roles(row,id)
    local result={}
    for _,role in ipairs({"tank","melee","healer","caster"}) do
        local n=E.Endgame:RoleScore("item:"..id,role)
        if n then result[#result+1]=role.." "..("%.1f"):format(n) end
    end
    row(#result>0 and "Relative stats   /   "..table.concat(result,"   ") or "Stats unavailable. Check the item tooltip.")
    row("Compare within one slot and role. Verify class, effects and set bonuses.")
end
function A:Goal(x,row,go,open)
    if x.kind=="item" or x.kind=="worn" then
        roles(row,x.id)
        if x.kind=="item" then
            row("Track wearing this item separately",review({kind="worn",id=x.id,name="Equip "..T.craft.Name(x.id)},open))
            row("Private supplies and transfers",go("supplyPlan"))
        end
    elseif x.kind=="quest" and x.id==7848 then
        row("Separate this hand-in from the full guide",go("accessPlan"))
        if E.CampaignAudit:Evidence(7848)=="held" then row("Combine objectives for Blackrock Depths",go("outing")) end
    elseif x.kind=="rank" or x.kind=="practice" then row("Battlegrounds and rank history",go("pvpGoals")) end
end
function A:Boss(row,open,b,index)
    local v=P.raids:Current()
    if not v or v.key~=b.key or not v.kills[index] then return end
    row("Personal kill recorded. Check your own loot.")
    for _,id in ipairs(b.g.bosses[index].loot or {}) do
        for _,wish in ipairs(P:Book().list) do
            if (wish.state=="saved" or wish.state=="primary") and wish.kind=="item" and wish.id==id and not select(2,P:Evidence(wish)) then
                local key=index.."/"..id
                if type(v.missed)=="table" and v.missed[key] then row("#"..id.." awarded elsewhere   /   Wish open")
                elseif not v.missed or type(v.missed)=="table" then
                    local x=wish
                    row("Confirm #"..id.." awarded elsewhere",function()
                        if T:Available() and v==P.raids:Current() and b==P.raids.card and b.index==index
                            and v.kills[index] and x.state~="done" and not select(2,P:Evidence(x)) then
                            v.missed=v.missed or {}
                            v.missed[key]=true
                            open("raidBoss")
                        end
                    end)
                end
            end
        end
    end
end
function A:Access()
    local side=P.Side()
    if not side or not T:Available() then return end
    E:LoadEndgame()
    local g=E:GetGuide("endgame_"..side:lower().."_molten_core")
    if not g or type(g.steps)~="table" then return end
    local ids,seen,n={},{},0
    for _,step in ipairs(g.steps) do
        local q=step.questId
        if q and q>0 and not seen[q] then
            seen[q]=true
            ids[#ids+1]=q
            if E.CampaignAudit:Evidence(q)=="done" then n=n+1 end
        end
    end
    return ids,n,side=="Alliance" and 6502 or 6602
end
E.ActivityPages.accessPlan=function(_,rows,open)
    local s,row,act,go=A:Page(rows,open,"accessPlan")
    if not s then return end
    local ids,n,onyxia=A:Access()
    if not ids then row("Check faction and Endgame content. Goals retained.");return end
    row("Molten Core shortcut   /   "..P:Quest(7848),review(P.Core(),open))
    row("Full guide   /   "..n.." of "..#ids.." hand-ins confirmed")
    row("Check entry route, lockout and standing separately.",go("raidVisits"))
    if E.CampaignAudit:Evidence(7848)=="held" then row("Plan the Core Fragment stop",go("outing")) end
    for _,q in ipairs(ids) do
        if q~=7848 then row("Related quest   /   "..P:Quest(q),review(quest(q),open)) end
    end
    row("Onyxia final quest   /   "..P:Quest(onyxia),review(quest(onyxia),open))
    row("Review the approach and group requirements",go("expeditions"))
end
-- Draw once from each item after Workshop locks and project claims.
function A.Allocate(needs,stock)
    local left,assigned={},{}
    for i,x in ipairs(needs) do
        if left[x.id]==nil then left[x.id]=stock(x.id) or false end
        if left[x.id] then
            local n=math.min(left[x.id],x.n)
            assigned[i]=n
            left[x.id]=left[x.id]-n
        end
    end
    return assigned
end
function A.validOuting(s)
    local r=s.outing
    if r~=nil and (type(r)~="table" or not A.clean(r.name,100) or not A.clean(r.id,170)
        or (r.before~=nil and not A.int(r.before,1,8)) or (r.points~=nil and not A.int(r.points,0,9999999))
        or not A.int(r.fare,0,999999999) or not A.int(r.prep,0,999999999)) then return false end
    if s.needs==nil then return true end
    if type(s.needs)~="table" or #s.needs>12 then return false end
    for _,x in ipairs(s.needs) do
        if type(x)~="table" or not A.clean(x.label,52) or not A.int(x.id,1,9999999) or not A.int(x.n,1,9999) then return false end
    end
    return true
end
function A.commands.need(text)
    local id,n,label=text:match("^(%d+) +(%d+) +(.+)$")
    id,n=tonumber(id),tonumber(n)
    local s=A:State()
    if not s or not A.int(id,1,9999999) or not A.int(n,1,9999) or not A.clean(label,52) then return end
    local list=s.needs or {}
    if #list>=12 then return end
    for _,x in ipairs(list) do if x.id==id and x.label==label then return end end
    list[#list+1]={id=id,n=n,label=label}
    s.needs=list
    A:Save(s)
    return "outing"
end
function A:Needs(s)
    local needs={}
    for _,x in ipairs(s.needs or {}) do needs[#needs+1]=x end
    for _,x in ipairs(P:Book().list) do
        if (x.state=="saved" or x.state=="primary") and x.kind=="quest" and x.id==7848 and x.potions and E.CampaignAudit:Evidence(7848)=="held" then
            needs[#needs+1]={id=13446,n=5,label="Optional Core preparation"}
        end
    end
    return needs,self.Allocate(needs,T.standing.Available)
end
local function supplies(s,row,act,go,input)
    local needs,have=A:Needs(s)
    row("Shared quantities   /   In listed order after Workshop reservations")
    for i,x in ipairs(needs) do
        local k=i
        row(x.label.."   /   "..T.craft.Name(x.id).."   /   "..(have[i] and have[i].." of "..x.n or "Check bags"))
        if s.needs and s.needs[i] then
            row("Remove need   /   "..x.label,act(function() table.remove(s.needs,k);A:Save(s) end))
        end
    end
    row("/ag plans need ITEM COUNT PURPOSE   /   Add a supply estimate",input("need"))
    row("Crafting projects and locked quantities",go("tripCraft"))
    row("Guild orders and confirmed deliveries",go("expGuild"))
    row("Private supplies and transfers",go("supplyPlan"))
end
function A:Run(row,open,r)
    local s=self:State()
    if not s or not r or not r.g then return end
    local rev=s.rev
    local label=s.outing and "Replace shared outing with " or "Plan shared outing to "
    row(label..(r.g.dungeon or r.g.title),function()
        local data=A:State()
        if not data or data.rev~=rev or not T:RunPlan(r) then return end
        local nextRun={id=r.g.id,name=r.g.dungeon or r.g.title,fare=r.fare,prep=r.training}
        if nextRun.name:find("Stratholme",1,true) then
            local rep=E.RepProgress.Read(529)
            if rep then nextRun.before,nextRun.points=rep.standing,rep.current end
        end
        if A.validOuting({outing=nextRun}) then data.outing=nextRun;A:Save(data);open("outing") end
    end)
end
function A.commands.outing(text)
    if text=="" then return "outing" end
    local fare,prep,name=text:match("^(%d+) +(%d+) +(.+)$")
    if A.clean(name,100) and T:Compare(name,tonumber(fare),tonumber(prep)) then return "tripRun" end
end
local function preview(row,open,x,note)
    local text,met=P:Evidence(x)
    for _,goal in ipairs(P:Book().list) do
        if goal.kind==x.kind and goal.id==x.id and goal.target==x.target then
            text,met=P:Evidence(goal)
            if goal.state=="paused" then text,met="Paused",true end
        end
    end
    row(x.name.."   /   "..text,review(x,open))
    if not met and note and (x.kind~="quest" or E.CampaignAudit:Evidence(x.id)=="held") then row(note) end
end
E.ActivityPages.outing=function(_,rows,open)
    local s,row,act,go,input=A:Page(rows,open,"outing")
    if not s then return end
    local r=s.outing
    row("/ag plans outing FARE PREP DUNGEON   /   Total costs in copper",input("outing"))
    row("Review role, meeting time and duration",go("agenda"))
    if r then
        row(r.name.."   /   One travel cost for all objectives")
        local b=T:Budget(r.fare,r.prep)
        local fmt=E.Workshop.Money
        if b then
            row("Protected "..fmt(b.goal).."   /   Spendable "..fmt(b.free).."   /   Plan "..fmt(b.total),go("tripFunds"))
            row(b.short>0 and "Defer or cut "..fmt(b.short).." to protect savings." or "Remaining after the visit   /   "..fmt(b.free-b.total))
        else row("Check your balance and reserves.") end
        if r.name=="Blackrock Depths" then
            preview(row,open,P.Core(),"Confirm the party route includes the Core Fragment.")
            preview(row,open,item(11684),"Optional Emperor stop. A short route may miss this drop.")
        elseif r.name:find("Stratholme",1,true) then
            preview(row,open,item(13335),"A route without Baron Rivendare misses the mount attempt.")
            preview(row,open,quest(5212),"Check the wing with your party. Verify each player's credit.")
            local st=AetherGuideCharDB.tripStanding
            local now=E.RepProgress.Read(529)
            if now and r.before then
                row("Argent Dawn standing   /   At planning "..r.before.."   /   Now "..now.standing)
                if now.standing==r.before and now.current and r.points then
                    row("Observed change since planning   /   "..(now.current-r.points).." points across all activities")
                end
            else row("Argent Dawn change unknown. Check reputation.") end
            if type(st)=="table" and st.fid==529 and A.int(st.goal,2,8) then
                preview(row,open,{kind="standing",id=529,target=st.goal,name="Argent Dawn"})
            end
            row("Compare Argent Dawn alternatives",go("tripStanding"))
        end
        row("Check route, boss stops, quests and personal return",act(function()
            local old=T.run
            if T:Compare(r.name,r.fare,r.prep) and T.run.g.id==r.id then return "tripRun" end
            T.run=old
            E:Print(E.L["Check dungeon content. Your plan is retained."])
        end))
        row("Agree on any extra stops with the group first",go("expShared"))
        row("Clear this itinerary only",act(function() s.outing=nil;A:Save(s) end))
    else
        row("Choose a dungeon and review its costs before saving.",go("expeditions"))
    end
    supplies(s,row,act,go,input)
end
