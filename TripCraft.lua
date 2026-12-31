-- A project is a target in current bags. Never use historical best counts,
-- planned output, mail or a bank snapshot as available reagents.
local E=AetherGuide
local T=E.ConnectedTrip
local C={}
T.craft=C

local function amount(v) return type(v)=="number" and v>=0 and v<1000000000 and v%1==0 end
function C:Stock(p,id,claims)
    local n=E.CampaignReadiness.Carried(id)
    local locks=p.c.craftReserves or {}
    if type(locks)~="table" then return end
    local reserved=locks[id] or locks[tostring(id)] or 0
    if not n or not amount(reserved) then return end
    claims=claims or T:Claims(id)
    if not claims then return end
    local owner=T:ClaimOwner(claims,id)
    if owner and owner~=p.project.name then return 0 end
    -- Finished items committed to another line must not also feed a recipe.
    local free=math.max(0,n-reserved)
    for _,a in ipairs(T:Allocation(id,n,reserved,claims)) do free=free-a.assigned end
    return math.max(0,free)
end

-- Expand every root together so a component batch can supply later recipes.
-- Omit price-based substitutions. A quote is a separate choice in the market.
function C.Expand(requested,have,recipe)
    local out={jobs={},buy={},order={},unverified={},stock={},cycle={},extra={},used={}}
    local function stock(id)
        local n=have(id)
        if not amount(n) then out.unknown=true;return 0 end
        out.stock[id]=n
        return n
    end
    local trees=E.Workshop.Forest(requested,{have=stock,recipe=recipe,price=function() end})
    if #trees~=#requested then out.truncated=true end
    local jobs={}
    local function visit(node)
        local id=node.id
        if node.have and node.have>0 then out.used[id]=(out.used[id] or 0)+node.have end
        if node.cycle or node.cut then out.cycle[id]=true end
        if node.mode=="buy" then
            if not out.buy[id] then out.order[#out.order+1]=id end
            out.buy[id]=(out.buy[id] or 0)+node.short
        elseif node.mode=="make" then
            for _,v in ipairs(node.children) do visit(v) end
            local r=jobs[id]
            if not r then
                r={id=id,times=0,now=0,made=node.made,maximum=node.madeMax,
                    verify=node.unconfirmed,uncertain=node.madeUnknown,prof=node.prof}
                jobs[id]=r
                out.jobs[#out.jobs+1]=r
            end
            r.times=r.times+node.times
            if r.verify then out.unverified[id]=true end
            out.extra[id]=(out.extra[id] or 0)+(node.surplus or 0)
        end
        if node.spare and node.spare>0 then out.extra[id]=math.max(0,(out.extra[id] or 0)-node.spare) end
    end
    for _,root in ipairs(trees) do visit(root) end
    -- A later root can introduce a recipe for an ingredient the earlier
    -- root already had. Order the merged jobs by dependencies again.
    local sorted,visited,visiting={}, {}, {}
    local function order(job)
        if visited[job] then return end
        if visiting[job] then out.cycle[job.id]=true;return end
        visiting[job]=true
        local deps={}
        local r=recipe(job.id)
        for id in pairs(r and r.r or {}) do if jobs[id] then deps[#deps+1]=id end end
        table.sort(deps)
        for _,id in ipairs(deps) do order(jobs[id]) end
        visiting[job]=nil
        visited[job]=true
        sorted[#sorted+1]=job
    end
    for _,job in ipairs(out.jobs) do order(job) end
    out.jobs=sorted
    -- Only allocate real material to the batches executable now. Do not
    -- count the output of an earlier planned batch until the bag update.
    local left={}
    for id,n in pairs(out.stock) do left[id]=n end
    for _,job in ipairs(out.jobs) do
        local r=recipe(job.id)
        if r and not out.cycle[job.id] and not job.verify and next(r.r) and not out.unknown and not out.truncated then
            local n=job.times
            for id,per in pairs(r.r) do
                if not amount(per) or per<1 or out.cycle[id] then n=0;break end
                n=math.min(n,math.floor((left[id] or 0)/per))
            end
            if n>0 then
                job.now=n
                for id,per in pairs(r.r) do left[id]=left[id]-n*per end
                out.first=out.first or job
            end
        end
    end
    table.sort(out.order)
    return out
end

function C:Plan()
    if not T:Available() then return end
    local p=T:Supply(AetherGuideCharDB.connectedTrip)
    if not p then return end
    local requests={}
    for _,l in ipairs(p.lines) do
        if l.missing>0 then requests[#requests+1]={id=l.id,count=l.missing} end
    end
    local claims=T:Claims()
    local plan=C.Expand(requests,function(id) return C:Stock(p,id,claims) end,E.Workshop.Recipe)
    plan.supply=p
    return plan
end
function C.Name(id)
    return (E.Workshop.Name(id) or "Item").." #"..id
end
E.ActivityPages.tripCraft=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Back to Journey plans",function() open("trip") end)
    if not T:Available() then row("Return outside combat.");return end
    if E.ProfData and E.ProfData.Ensure then E.ProfData:Ensure() end
    local p=C:Plan()
    if not p then row("Select a chapter and an open crafting project with items.");return end
    row(p.supply.project.name.."   /   Current bags after reservations")
    if p.unknown or p.truncated then row("Incomplete inventory or recipe tree. Verify quantities before continuing.");return end
    if p.supply.missing==0 then row("Project supplied.");return end
    if p.first then row("Make now   /   "..C.Name(p.first.id).."   /   "..p.first.now.." batches") end
    row("Craft manually. The plan updates when your bags change.")
    for i,j in ipairs(p.jobs) do
        row(i..". "..C.Name(j.id).."   /   "..j.times.." batches   /   "..j.now.." ready")
        if j.verify then row("Check recipe knowledge in your profession window.") end
        if j.uncertain or (j.maximum and j.maximum>j.made) then row("Yield uncertain. Check the actual output after each batch.") end
        if (p.extra[j.id] or 0)>0 then row("Planned surplus   /   "..p.extra[j.id]) end
    end
    for _,item in ipairs(p.order) do
        local id=item
        if p.cycle[id] then row("Recipe loop or depth limit. Find a separate source.") end
        row("Source "..p.buy[id].."   /   "..C.Name(id),function()
            if T.market:Select(p,id) then open("tripMarket") else open("tripCraft") end
        end)
    end
    if T.town then row("Compare sourcing plans and order deadlines",function() open("townWorkshop") end) end
    row("Refresh from bags",function() open("tripCraft") end)
end
