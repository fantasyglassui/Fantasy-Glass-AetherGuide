-- Workshop plans use the same reservations and observed materials as Journey.
local E=AetherGuide
local T=E.ConnectedTrip
local B=T.town
local function now() return E.ProfData.Now() end
local function integer(n,max) return B.Int(n,max) and n>0 end
local function remaining(at)
    local mins=math.ceil((at-now())/60)
    return mins<=0 and "Due now" or mins.." min remaining"
end
B.commands.due=function(_,a)
    local index,mins=a:match("^(%d+) +(%d+)$")
    mins=tonumber(mins)
    local order=index and E.CraftOrders.Get(E.CraftOrders.Store(),tonumber(index))
    if not order or order.done or not B.Int(mins,525600) then return false end
    order.townDue=mins>0 and now()+mins*60 or nil
    return true,"townWorkshop"
end
B.commands.loop=function(p,a)
    local name,total,back,buffer=a:match("^(%a+) +(%d+) +(%d+) +(%d+)$")
    total,back,buffer=tonumber(total),tonumber(back),tonumber(buffer)
    name=name and name:lower()
    if not integer(total,240) or not integer(back,240) or not B.Int(buffer,240)
        or back+buffer>=total or (name~="mining" and name~="herbalism") then return false end
    p.loop={name=name=="mining" and "Mining" or "Herbalism",total=total,back=back,buffer=buffer}
    return true,"townWorkshop"
end
function B:StartLoop(p,offer,preview)
    if not offer or offer~=p.loop or not preview or T:RunHeld() or E:IsHardcoreProfile() or T.partner.plan
        or preview.name~=offer.name or not T.workshop:Start(preview) then return false end
    local t=AetherGuideCharDB.connectedTrip
    local start=now()
    t.skill.turn=start+(offer.total-offer.back-offer.buffer)*60
    t.skill.due=start+offer.total*60
    T.workshop.name=offer.name
    return "tripSkills"
end
function B.Timer(t)
    local s=t and t.skill
    if type(s)~="table" or type(s.turn)~="number" or type(s.due)~="number" then return end
    if now()>=s.turn then return "Head back now   /   "..remaining(s.due),true end
    return "Turn back   /   "..remaining(s.turn)
end
local function route(p,row,t)
    local offer=p.loop
    local text=B.Timer(t)
    if text then row(text);row("Review gathering route",function() return "tripSkills" end);return end
    row("/ag journey trip loop Mining 20 4 4   /   Total, return and buffer in minutes",B.Input("loop"))
    if not offer or t then return end
    local v=T.workshop:Plan(offer.name)
    row(offer.name.."   /   "..(offer.total-offer.back-offer.buffer).." min out and gathering, "..offer.back.." back, "..offer.buffer.." spare")
    if not v then row("Check your profession, route and current destination.");return end
    row(T.workshop:Text(v))
    row("Target "..v.target.."   /   "..#v.stops.." stops   /   Return to "..v.chapter.." step "..v.step)
    if v.allowed and not E:IsHardcoreProfile() and not T.partner.plan then
        row("Start timed loop",function() return B:StartLoop(p,offer,v) end)
    else row("Hold departure. Check your tools, bag space, skill and safety profile.") end
    row("Cancel timed plan",function() if p.loop==offer then p.loop=nil end end)
end
local function sources(p,row,id)
    local d=E.ProfData.data
    local name
    for _,r in pairs(d.recipes) do
        if type(r)=="table" and r.makes==id and B.Text(r.name) then name=r.name;break end
    end
    name=name or E.Workshop.Name(id)
    if B.Text(name) then
        row("Find recipe   /   "..name,function()
            return B:Search(p,name) and "townRecipes" or false
        end)
    end
end
local function others(id)
    local me,key=E.ProfAlts:Me()
    local chars=AetherGuideDB.profChars
    local alts=key and E.ProfAlts.Holders(chars,key,id) or {}
    return alts,me and me.bank and me.bank[id]
end
local function requests(p,row,plan)
    local current=p.assignment
    if current then
        local n=plan and current.project==plan.supply.project.name and current.index==AetherGuideCharDB.craftProjects.current and plan.buy[current.id]
        row("Transfer checklist   /   "..current.name.."   /   "..T.craft.Name(current.id))
        row(n and ("Verify up to "..math.min(n,current.count).." on receipt") or "Recheck the project before transferring.")
        row("Clear assignment",function() if current==p.assignment then p.assignment=nil end end)
    end
    if not plan or plan.unknown or plan.truncated or next(plan.cycle) then
        row("Select an open project with verified inventory and components.")
        return
    end
    for _,j in ipairs(plan.jobs) do
        if j.verify then sources(p,row,j.id) end
    end
    for _,id in ipairs(plan.order) do
        local item,need=id,plan.buy[id]
        local alts,bank=others(item)
        row("Need "..need.."   /   "..T.craft.Name(item))
        if bank and bank>0 then row("Bank snapshot   /   Withdraw up to "..math.min(bank,need).." before shopping.") end
        for i=1,math.min(3,#alts) do
            local alt=alts[i]
            local amount=math.min(alt.n,need)
            local seen=AetherGuideDB.profChars[alt.key]
            local at=math.max(seen.time or 0,seen.bankTime or 0)
            row("Last seen   /   "..alt.name.." x"..alt.n.."   /   "..(at>0 and math.max(0,math.floor((now()-at)/60)).." min ago" or "Time unknown"))
            if not current then
                row("Assign "..amount.." to "..alt.name.." locally",function()
                    local f=T.craft:Plan()
                    if not f or f.supply.project~=plan.supply.project or f.buy[item]~=need or p.assignment then return false end
                    for _,h in ipairs(others(item)) do
                        if h.key==alt.key and h.n==alt.n then
                            p.assignment={id=item,name=h.name,count=amount,project=f.supply.project.name,index=AetherGuideCharDB.craftProjects.current}
                            return "townWorkshop"
                        end
                    end
                    return false
                end)
            end
        end
        row("Compare auction stacks",function()
            return T.market:Select(plan,item) and "tripMarket" or false
        end)
    end
end
B.commands.pair=function(p,a)
    if not B.Text(a,32) then return false end
    E.ProfData:Ensure()
    for _,r in pairs(E.ProfData.data.recipes) do
        if type(r)=="table" and r.profession and r.profession:lower()==a:lower() then
            p.prof=r.profession
            p.path=nil
            return true,"townWorkshop"
        end
    end
    return false
end
local function pairing(p,row)
    row("/ag journey trip pair Blacksmithing   /   Review profession options",B.Input("pair"))
    if not p.prof then return end
    row(p.prof.."   /   Gathering matches in the recipe catalogue")
    local matches=E.ProfessionPlan:Pairs(p.prof)
    for _,k in ipairs({"Mining","Herbalism","Skinning"}) do
        if matches[k] then row(k.."   /   "..matches[k].." ingredient references") end
    end
    local choices=E.ProfessionPlan:Specs(p.prof)
    if #choices>0 then row("Preview one path. Verify current specialization at the trainer.") end
    for _,option in ipairs(choices) do
        local x=option
        local label=x.text..(x.level and ("   /   Level "..x.level) or "")
        if p.path and p.path~=x.text then row("Excluded by preview   /   "..label)
        else
            row((p.path and "Cancel specialization preview   /   " or "Preview   /   ")..label,function()
                if p.path then p.path=nil else p.path=x.text end
            end)
        end
    end
end
B.Page("townWorkshop",function(p,row,t)
    E.ProfData:Ensure()
    row("Plan withdrawals, training and vendors before dependent crafts.")
    row("Batches and shared materials",function() return "tripCraft" end)
    row("Compare making, buying and selling",function() return "townEconomy" end)
    row("Recipe sources and Atlas",function() return "townRecipes" end)
    row("Orders   /   /ag journey trip due NUMBER MINUTES   /   0 clears",B.Input("due"))
    for i,o in ipairs(E.CraftOrders.Sorted(E.CraftOrders.Store())) do
        if not o.done then
            row(i..". "..T.craft.Name(o.id).." x"..o.count.."   /   "..(type(o.townDue)=="number" and remaining(o.townDue) or "No deadline"))
            sources(p,row,o.id)
        end
    end
    route(p,row,t)
    pairing(p,row)
    requests(p,row,T.craft:Plan())
end)
