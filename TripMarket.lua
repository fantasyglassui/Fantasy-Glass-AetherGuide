-- Compare only the current page visited by the player. No queries or bids.
local E=AetherGuide
local T=E.ConnectedTrip
local M={ttl=60}
T.market=M
local function qty(v) return type(v)=="number" and v>0 and v%1==0 and v<10000000000 end
local function valid(row)
    return qty(row.count) and row.count<=100000 and qty(row.price) and not row.variant and not row.mine
end
local function better(a,b)
    return not b or a.cost<b.cost or (a.cost==b.cost and
        (a.units<b.units or (a.units==b.units and a.actions<b.actions)))
end
-- A bounded zero-or-one choice for each distinct visible row. Descending
-- demand ensures the same auction is never selected twice.
function M.Compare(rows,need,free)
    if not qty(need) or need>500 or #rows>50 or type(free)~="number" or free<0 then return end
    local dp={[0]={cost=0,units=0,actions=0}}
    local single
    for i,r in ipairs(rows) do
        if valid(r) then
            for d=need-1,0,-1 do
                local prev=dp[d]
                if prev then
                    local n={cost=prev.cost+r.price,units=prev.units+r.count,actions=prev.actions+1,prev=prev,index=i}
                    local target=math.min(need,n.units)
                    if better(n,dp[target]) then dp[target]=n end
                    if d==0 and target==need and better(n,single) then single=n end
                end
            end
        end
    end
    local best=dp[need]
    if not best then return end
    local indices={}
    local cursor=best
    while cursor and cursor.index do table.insert(indices,1,cursor.index);cursor=cursor.prev end
    return {cost=best.cost,count=best.units,actions=best.actions,surplus=best.units-need,indices=indices,
        short=math.max(0,best.cost-free),single=single and single.cost}
end

local function scope()
    local realm=E.RealmKey()
    local map=C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
    if not qty(map) or realm=="realm" then return end
    local h=E.AuctionPrices.HouseHere()
    if h=="Neutral" and not E.AuctionPrices.NEUTRAL_MAPS[map] then return end
    return realm.." / "..h
end
function M:House(on)
    self.scope=on and scope() or nil
    self.page=nil
    E:FireEvent("TRIP_MARKET_CHANGED")
end
function M:Observe(list)
    self.page=nil
    if self.scope and self.scope==scope() and type(list)=="table" then
        self.page={at=E.Now(),scope=self.scope,items=list}
        local page=self.page
        if C_Timer and C_Timer.After then
            C_Timer.After(self.ttl,function()
                if M.page==page then M.page=nil;E:FireEvent("TRIP_MARKET_CHANGED") end
            end)
        end
    end
    E:FireEvent("TRIP_MARKET_CHANGED")
end
function M:Fresh()
    local p=self.page
    if not p or p.scope~=self.scope or p.scope~=scope() then return end
    local age=E.Now()-p.at
    if age>=0 and age<self.ttl then return p,age end
end
function M:Select(plan,id)
    if not plan or not qty(id) then return false end
    local current=T.craft:Plan()
    if not current or current.unknown or current.truncated or not current.buy[id]
        or current.supply.project~=plan.supply.project or current.supply.key~=plan.supply.key then return false end
    self.pin={id=id,owner=current.supply.c,project=current.supply.project}
    return true
end
function M:Need()
    local pin=self.pin
    if not pin or pin.owner~=AetherGuideCharDB then return end
    local p=T.craft:Plan()
    if p and p.supply.project==pin.project and not p.unknown and not p.truncated then return pin.id,p.buy[pin.id] or 0 end
end

-- Manual incoming quantities reduce the proposed purchase, never bag stock.
-- Use the last observed count, not summed BAG_UPDATE messages.
function M:Receipt()
    if not AetherGuideCharDB or E.saveBlocked then return end
    local r=AetherGuideCharDB.tripIncoming
    if not r then return end
    if type(r)~="table" or not qty(r.id) or not qty(r.n) or type(r.last)~="number" then return end
    local now=E.CampaignReadiness.Carried(r.id)
    if not now then return r end
    r.n=math.max(0,r.n-math.max(0,now-r.last))
    r.last=now
    if r.n==0 then AetherGuideCharDB.tripIncoming=nil;return end
    return r
end
function M:Mark(n)
    if not T:Available() then return false end
    local c=AetherGuideCharDB
    if n==0 then c.tripIncoming=nil;return true end
    local id,need=self:Need()
    local prior=self:Receipt()
    if not id or not qty(n) or n>100000 or need==0 or (prior and prior.id~=id) then return false end
    local current=E.CampaignReadiness.Carried(id)
    if not current then return false end
    c.tripIncoming={id=id,n=n,last=current}
    self.page=nil
    return true
end
function M:Review()
    local id,missing=self:Need()
    if not id then return end
    local pending=self:Receipt()
    local incoming=pending and pending.id==id and pending.n or 0
    local need=math.max(0,missing-incoming)
    local page,age=self:Fresh()
    local b=T:Budget(0,0)
    local rows=page and page.items[id]
    return {id=id,need=need,missing=missing,incoming=incoming,age=age,page=page,rows=rows,
        free=b and b.free,deal=rows and b and M.Compare(rows,need,b.free)}
end
E:OnGameEvent("BAG_UPDATE_DELAYED","TripReceipts",function() M:Receipt() end)
E:OnGameEvent("PLAYER_MONEY","TripQuotes",function() M.page=nil end)
E:OnGameEvent("PLAYER_LOGOUT","TripQuotes",function() M.pin=nil;M.page=nil;M.scope=nil end)

E.ActivityPages.tripMarket=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local money=E.Workshop.Money
    row("Return to project queue",function() open("tripCraft") end)
    if not T:Available() then row("Return after combat.");return end
    local r=M:Receipt()
    if r then row("Marked incoming   /   "..T.craft.Name(r.id).." x"..r.n.."   /   /ag journey trip incoming 0 to clear") end
    local v=M:Review()
    if not v then row("Choose a missing material in the project queue.");return end
    row(T.craft.Name(v.id).."   /   "..v.missing.." missing, "..v.incoming.." incoming")
    if v.need==0 then row("No additional purchase needed.");return end
    row("Find "..v.need.."   /   "..(v.free and money(v.free).." spendable" or "Budget unknown"))
    row("After buying, set the outstanding quantity with /ag journey trip incoming COUNT")
    if not v.rows then
        row("Browse this item at the Auction House to refresh offers. A daily low has no quantity.")
        return
    end
    row(v.page.scope.."   /   Visible page only   /   "..v.age.."s ago")
    local best=v.deal
    if best then
        if best.short>0 then row("Lowest full order exceeds your budget by "..money(best.short)..".")
        else
            row("Compare "..best.actions.." stacks   /   "..money(best.cost).." total   /   "..best.surplus.." extra")
            local which={}
            for _,i in ipairs(best.indices) do which[#which+1]=tostring(v.rows[i].row or i) end
            row("Check auction rows "..table.concat(which,", ").." before purchasing in game.")
            if best.actions>1 and best.single then row("One purchase   /   "..money(best.single).."   /   Difference "..money(best.single-best.cost)) end
        end
    elseif v.need>500 then row("Over 500 requested. Compare visible stacks individually.")
    else row("No verified full order on this page. Consider gathering or waiting.") end
    for i,x in ipairs(v.rows) do
        local why=x.mine and "Own listing" or x.variant and "Check variant" or not qty(x.price) and "Bid only"
        local price=qty(x.price) and money(x.price).." total   /   "..money(math.floor(x.price/x.count+0.5)).." each" or ""
        if not why and v.free and x.price>v.free then why="Over by "..money(x.price-v.free) end
        row("Row "..(x.row or i).."   /   "..x.count.." units   /   "..price..(why and "   "..why or ""))
    end
end
