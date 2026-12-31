-- Keep scenario assumptions, current asks and confirmed transfers separate.
local E=AetherGuide
local T=E.ConnectedTrip
local B=T.town
T.TRANSFERS=64
local desk=E.TradingDesk
local function money(v)
    if not v then return "Unknown" end
    return (v<0 and "-" or "")..E.Workshop.Money(math.floor(math.abs(v)+.5))
end
local function rate()
    local cut=desk:Cut()
    if type(cut)=="number" and cut>=0 and cut<1 then return cut end
end
function B.Scenario(cost,sale,deposit,expired,cut)
    if not B.Int(cost) or not B.Int(sale) or not B.Int(deposit) or not B.Int(expired,20)
        or type(cut)~="number" or not (cut>=0 and cut<1) then return end
    local lost=deposit*expired
    local price=desk.MinPrice({cost=cost,cut=cut,deposit=deposit,listings=expired+1,depositBack=true})
    local fee=math.ceil(sale*cut)
    return {fee=fee,lost=lost,profit=sale-fee-cost-lost,breakEven=math.ceil(price.each),cash=cost+lost+deposit}
end
B.commands.sale=function(p,a)
    local cost,sell,dep,n=a:match("^(%d+) +(%d+) +(%d+) +(%d+)$")
    cost,sell,dep,n=tonumber(cost),tonumber(sell),tonumber(dep),tonumber(n)
    if not B.Scenario(cost,sell,dep,n,rate()) then return false end
    p.sale={cost=cost,sell=sell,deposit=dep,expired=n}
    return true,"townEconomy"
end
B.commands.rate=function(p,a)
    local n=tonumber(a)
    if not B.Int(n) then return false end
    p.hour=n>0 and n or nil
    return true,"townEconomy"
end
B.commands.value=function(p,a)
    local id,cost=a:match("^(%d+) +(%d+)$")
    id,cost=tonumber(id),tonumber(cost)
    if not B.Int(id,9999999) or id==0 or not B.Int(cost) then return false end
    p.values=p.values or {}
    local n=0
    for _ in pairs(p.values) do n=n+1 end
    if not p.values[id] and n>=24 then return false end
    p.values[id]=cost>0 and cost or nil
    return true,"townEconomy"
end
function B.CompareCosts(plan,free,asks,values,cut)
    if not plan or plan.unknown or plan.truncated or next(plan.cycle) or not cut then return end
    local function price(items)
        local cash,value=0,0
        for id,n in pairs(items) do
            local offer=asks[id] and T.market.Compare(asks[id],n,free)
            if offer and cash then cash=cash+offer.cost else cash=nil end
            if value and B.Int(values[id]) then value=value+values[id]*n else value=nil end
        end
        return cash,value
    end
    local missing,marked=price(plan.buy)
    local _,owned=price(plan.used)
    local target={}
    for _,l in ipairs(plan.supply.lines) do
        if l.missing>0 then target[l.id]=(target[l.id] or 0)+l.missing end
    end
    local buy=price(target)
    return {cash=missing,buy=buy,held=owned,inputs=owned and marked and owned+marked,
        net=owned and owned-math.ceil(owned*cut),free=free}
end
local function costRows(p,row,b,cut)
    E.ProfData:Ensure()
    local plan=T.craft:Plan()
    if not plan or plan.supply.missing==0 then return end
    local page,age=T.market:Fresh()
    local v=B.CompareCosts(plan,b.free,page and page.items or {},p.values or {},cut)
    if not v then row("Check inventory and recipe dependencies before pricing.");return end
    local function quote(n)
        if not n then return "Check current listings" end
        return money(n)..(n>b.free and ("   /   Short "..money(n-b.free)) or "   /   Within budget")
    end
    row("Make   /   Missing inputs in whole stacks   /   "..quote(v.cash))
    row("Buy finished items   /   "..quote(v.buy))
    row(page and (page.scope.."   /   Page observed "..age.."s ago") or "Refresh the Auction House page for quantities.")
    if T.market:Receipt() then row("Incoming items still excluded. Check delivery before buying.") end
    if next(plan.unverified) then row("Recipe knowledge unconfirmed. Verify before spending.") end
    row("Model input value   /   /ag journey trip value ITEMID COPPER_EACH   /   0 clears",B.Input("value"))
    local keys={}
    for id in pairs(plan.used) do keys[id]=true end
    for id in pairs(plan.buy) do keys[id]=true end
    local list={}
    for id in pairs(keys) do list[#list+1]=id end
    table.sort(list)
    for _,id in ipairs(list) do
        row(T.craft.Name(id).."   /   "..(plan.used[id] or 0).." owned, "..(plan.buy[id] or 0).." missing   /   "..money(p.values and p.values[id]).." each")
    end
    row("All inputs at your prices   /   "..money(v.inputs))
    row("Sell owned inputs instead   /   "..money(v.net).." after assumed fee, before listing losses")
    row("Review component queue",function() return "tripCraft" end)
end
-- Two explicit confirmations linked by a player-provided reference and
-- a specific pair of local characters. No message, mail or wallet change.
local function book()
    if not AetherGuideDB then return end
    local records=AetherGuideDB.townTransfers
    if records==nil then return {} end
    if type(records)=="table" and #records<=T.TRANSFERS then
        for _,v in ipairs(records) do
            if type(v)~="table" or not B.Text(v.ref,24) or not B.Text(v.from,120) or not B.Text(v.to,120)
                or not B.Int(v.amount) or type(v.sent)~="number" then return end
        end
        return records
    end
end
function B.Transfer(list,who,other,ref,amount,inbound,at)
    if not list or not who or not other or who==other or not B.Text(ref,24)
        or not ref:match("^[%w_-]+$") or not B.Int(amount) or amount==0 then return false end
    ref=ref:lower()
    for _,v in ipairs(list) do
        if v.ref==ref then
            if not inbound or v.received or v.from~=other or v.to~=who or v.amount~=amount or at<v.sent then return false end
            v.received=at
            return true
        end
    end
    if inbound or #list>=T.TRANSFERS then return false end
    list[#list+1]={ref=ref,from=who,to=other,amount=amount,sent=at}
    return true
end
B.commands.transfer=function(p,a)
    local action,name,ref,amount=a:match("^(%a+) +(%S+) +(%S+) +(%d+)$")
    if action~="sent" and action~="received" then return false end
    local here,me=E.ProfAlts:Me()
    if not here or not here.realm or not here.faction then return false end
    local key
    for id,char in pairs(AetherGuideDB.profChars) do
        if char.name==name and here.realm==char.realm and here.faction==char.faction then
            if key then return false end
            key=id
        end
    end
    local list=book()
    if not B.Transfer(list,me,key,ref,tonumber(amount),action=="received",E.ProfData.Now()) then return false end
    AetherGuideDB.townTransfers=list
    return true,"townLedger"
end
B.Page("townLedger",function(p,row)
    row("Manual transfers   /   Two character confirmations per reference")
    row("/ag journey trip transfer sent NAME REF COPPER",B.Input("transfer sent"))
    row("/ag journey trip transfer received NAME REF COPPER",B.Input("transfer received"))
    row("Use the other character's exact name. Only confirm after the money moves.")
    local _,me=E.ProfAlts:Me()
    local list=book()
    if not list or not me then row("Check account records.");return end
    row(#list.." of "..T.TRANSFERS.." account records. Full books keep existing references.")
    local personal,pending,matched=0,0,0
    for _,v in ipairs(list) do
        if v.from==me then personal=personal-v.amount end
        if v.received then
            if v.to==me then personal=personal+v.amount end
            matched=matched+1
        else pending=pending+v.amount end
        if p.account or v.from==me or v.to==me then
            local chars=AetherGuideDB.profChars
            row(v.ref.."   /   "..((chars[v.from] or {}).name or "Unknown").." to "..((chars[v.to] or {}).name or "Unknown").."   /   "..money(v.amount)..(v.received and " matched" or " in transit"))
        end
    end
    row("My net transfers   /   "..money(personal))
    row(p.account and "Show only this character" or "Show account transfers",function() p.account=not p.account end)
    if p.account then row(matched.." matched   /   No account income   /   "..money(pending).." in transit") end
end)
B.Page("townEconomy",function(p,row)
    local b=T:Budget(0,0)
    if not b then row("Check wallet and savings first.");return end
    local cut=rate()
    row("Wallet "..money(b.money).."   /   Protected "..money(b.goal).."   /   Free "..money(b.free))
    row("Savings and combined expenses",function() return "tripFunds" end)
    row("Character transfers",function() return "townLedger" end)
    row("Goal forecast   /   /ag journey trip rate NET_COPPER_PER_HOUR",B.Input("rate"))
    local gap=0
    for _,v in ipairs(T.funds:Coverage(b.money,0) or {}) do
        row(v.name.."   /   "..money(v.gap).." to go")
        gap=gap+v.gap
    end
    if gap>0 and B.Int(p.hour) and p.hour>0 then
        row("If all new earnings go to goals   /   "..math.ceil(gap*60/p.hour).." minutes at your assumed rate")
    end
    row("Trading Desk   /   Watch list")
    local store=desk.Store()
    local pin=T.market.pin
    if pin and pin.owner==AetherGuideCharDB and T.market:Need() then
        local watched=store.watch[pin.id]
        row((watched and "Stop watching " or "Watch ")..T.craft.Name(pin.id),function()
            if pin~=T.market.pin or not T.market:Need() or store.watch[pin.id]~=watched then return false end
            if watched then desk.Unwatch(store,pin.id) else return desk.Watch(store,pin.id) and "townEconomy" or false end
        end)
    end
    for _,id in ipairs(desk.Watched(store)) do row(desk:WatchLine(id)) end
    if not cut then row("Confirm auction fees.");return end
    row(("Sale estimate   /   %.2f%% fee, final deposit returned"):format(cut*100))
    row("/ag journey trip sale COST PRICE DEPOSIT EXPIRIES   /   Copper per stack",B.Input("sale"))
    local s=p.sale
    local q=s and B.Scenario(s.cost,s.sell,s.deposit,s.expired,cut)
    if q then
        row("Cost "..money(s.cost).."   /   Sale "..money(s.sell).."   /   Break-even "..money(q.breakEven))
        row("Fee "..money(q.fee).."   /   Lost deposits "..money(q.lost).."   /   Estimated net "..money(q.profit))
        row("Cash needed before sale   /   "..money(q.cash)..(q.cash>b.free and "   /   Above budget" or ""))
        local old=s.expired
        row("Model one more expiry",function()
            if p.sale~=s or s.expired~=old or s.expired>=20 then return false end
            s.expired=s.expired+1
        end)
        row("Clear scenario",function() if p.sale==s then p.sale=nil end end)
    end
    costRows(p,row,b,cut)
end)
