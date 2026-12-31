-- Named promises sit inside the same wallet as the account and character floors.
local E=AetherGuide
local T=E.ConnectedTrip
local F={limit=8}
T.funds=F
local function amount(n) return type(n)=="number" and n>=0 and n<10000000000 and n%1==0 end
local function valid(name)
    return type(name)=="string" and #name<=32 and name:find("%S") and not name:find("[%c|]")
end
local function money(n)
    return E.Workshop and E.Workshop.Money(n) or tostring(n).." copper"
end
function F:Read()
    local saved=AetherGuideCharDB and AetherGuideCharDB.tripFunds
    local rows,seen,total={}, {},0
    if saved==nil then return rows,total end
    if type(saved)~="table" or #saved>self.limit then return end
    for k,v in pairs(saved) do
        if not amount(k) or k<1 or k>#saved or type(v)~="table" or not valid(v.name)
            or seen[v.name:lower()] or not amount(v.target) or v.target==0 or not amount(v.hold)
            or v.hold>v.target then return end
        seen[v.name:lower()]=true
    end
    for i=1,#saved do
        local v=saved[i]
        if not v then return end
        total=total+v.hold
        if not amount(total) then return end
        rows[i]={name=v.name,hold=v.hold,target=v.target}
    end
    return rows,total
end
function F:Total()
    local _,n=self:Read()
    return n
end
-- Stable creation order protects the oldest allocations first. Never shrink
-- their promised amounts in response to an external wallet change.
function F:Coverage(cash,cost)
    local rows=self:Read()
    if not rows or not amount(cash) or not amount(cost) then return end
    local after=math.max(0,cash-cost)
    for _,v in ipairs(rows) do
        v.covered=math.min(cash,v.hold)
        v.after=math.min(after,v.hold)
        v.gap=v.target-v.covered
        cash=cash-v.covered
        after=after-v.after
    end
    return rows
end
function F:Preview(name,hold,target)
    if not T:Available() or not valid(name) or not amount(hold) or not amount(target) or hold>target then return end
    local b=T:Budget(0,0)
    local rows,total=self:Read()
    if not b or not rows then return end
    local desk=AetherGuideDB and AetherGuideDB.tradeDesk
    local account=type(desk)=="table" and tonumber(desk.reserve) or 0
    local own=AetherGuideCharDB.tripSavings or 0
    if not amount(account) or not amount(own) then return end
    local k={name,hold,target,b.money,account,own}
    local index,prior=#rows+1,0
    for i,v in ipairs(rows) do
        k[#k+1]=table.concat({v.name,v.hold,v.target},"|")
        if v.name:lower()==name:lower() then index=i;prior=v.hold end
    end
    if index>self.limit or (target==0 and not rows[index]) then return end
    if target==0 then table.remove(rows,index)
    else rows[index]={name=name,hold=hold,target=target} end
    local sum=total-prior+hold
    if not amount(sum) then return end
    local floor=math.max(account,own,sum)
    return {owner=AetherGuideCharDB,name=name,hold=hold,prior=prior,target=target,key=table.concat(k,"|"),
        rows=rows,free=b.free,nextFree=math.max(0,b.money-floor),uncovered=math.max(0,floor-b.money)}
end
function F:Apply(p)
    if not p or self.pending~=p or p.owner~=AetherGuideCharDB then return false end
    self.pending=nil
    local fresh=self:Preview(p.name,p.hold,p.target)
    if not fresh or fresh.key~=p.key then return false end
    fresh.owner.tripFunds=#fresh.rows>0 and fresh.rows or nil
    return true
end
function F:Quote(first,second)
    local b=T:Budget(first,second)
    if not b or not amount(b.total) then return end
    b.impacts=self:Coverage(b.money,b.total)
    b.under=math.max(0,b.goal-b.money)
    b.defer=first<=b.free and second>0 and b.short>0
    return b
end
function F:Impacts(row,b)
    for _,v in ipairs(b.impacts or {}) do
        if v.after<v.covered then row(v.name.." would lose "..money(v.covered-v.after).." of coverage.") end
    end
    if b.under>0 then row("Already below protected savings by "..money(b.under)..".") end
end
function F:Rows(row,action)
    local c=AetherGuideCharDB
    local q=self.cart
    if q and q.owner~=c then q=nil end
    local b=self:Quote(q and q.first or 0,q and q.second or 0)
    if not b then row("Check your wallet and saved goals. No spending estimate available.");return end
    row("On hand  "..money(b.money).."   /   Protected  "..money(b.goal).."   /   Free  "..money(b.free))
    row("The highest of named savings, your character floor and account floor applies.")
    for _,v in ipairs(b.impacts) do
        row(v.name.."   /   "..money(v.covered).." covered of "..money(v.hold).." promised")
        row("Target  "..money(v.target).."   /   Gap  "..money(v.gap))
    end
    self:Impacts(row,b)
    row("/ag journey trip fund HOLD TARGET NAME   /   Copper amounts. Use 0 0 to remove.")
    local p=self.pending
    if p and p.owner==c then
        row((p.target==0 and "Remove " or "Review ")..p.name.."   /   "..money(p.prior).." > "..money(p.hold))
        row("Target  "..money(p.target).."   /   Spendable  "..money(p.free).." > "..money(p.nextFree))
        if p.uncovered>0 then row("Unfunded after change   /   "..money(p.uncovered)) end
        row("Confirm savings change",action(function() return F:Apply(p) end,"tripFunds"))
        row("Keep existing goals",action(function() if F.pending==p then F.pending=nil;return true end end,"tripFunds"))
    end
    row("/ag journey trip spend ESSENTIAL OPTIONAL   /   Preview only, in copper")
    if q then
        row("Combined cost  "..money(q.first).." + "..money(q.second).." = "..money(b.total))
        if b.short>0 then row("Shortfall  "..money(b.short)..(b.defer and "   /   Defer optional supplies" or "   /   Review the plan"))
        else row("After expenses  "..money(b.free-b.total).." spendable") end
        row("Decline expenses",action(function() if F.cart==q then F.cart=nil;return true end end,"tripFunds"))
    end
end
E:OnGameEvent("PLAYER_LOGOUT","TripFunds",function() F.pending=nil;F.cart=nil end)
