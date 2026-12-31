-- Compare documented sources at the character's current standing. A
-- projection does not consume items or mark a quest or hand-in complete.
local E=AetherGuide
local T=E.ConnectedTrip
local R={}
T.standing=R
local function valid(v) return type(v)=="number" and v>0 and v<10000000 and v%1==0 end
local function load()
    if E.LoadEndgame then E:LoadEndgame() end
    E.RepFacts.Data(true)
end
local function available(id)
    local n=E.CampaignReadiness.Carried(id)
    if not n then return end
    local c=AetherGuideCharDB
    local locks=c.craftReserves or {}
    if type(locks)~="table" then return end
    local locked=locks[id] or locks[tostring(id)] or 0
    if locked~=0 and not valid(locked) then return end
    local free=math.max(0,n-locked)
    if type(c.craftProjects)=="table" and type(c.craftProjects.list)=="table" then
        for _,a in ipairs(T:Allocation(id,n,locked)) do free=free-a.assigned end
    end
    return free,n
end
R.Available=available
function R.Batch(left,act,stock)
    if not valid(left) or not valid(act.gain) or not act.items or not next(act.items) then return end
    local b={n=math.ceil(left/act.gain),materials={}}
    b.extra=b.n*act.gain-left
    b.ready=b.n
    local needs={}
    for _,it in ipairs(act.items) do
        if not valid(it[1]) or not valid(it[2]) then return end
        if not needs[it[1]] then b.materials[#b.materials+1]={id=it[1]};needs[it[1]]=0 end
        needs[it[1]]=needs[it[1]]+it[2]
    end
    for _,line in ipairs(b.materials) do
        local per=needs[line.id]
        line.free,line.carried=stock(line.id)
        line.need=per*b.n
        if line.free then
            line.missing=math.max(0,line.need-line.free)
            b.ready=math.min(b.ready,math.floor(line.free/per))
        else b.unknown=true;b.ready=0 end
    end
    return b
end
function R:Preview(fid,goal)
    if not T:Available() or not valid(fid) or not valid(goal) or goal<2 or goal>8 then return false end
    load()
    if not E.RepCenter:Factions()[fid] and not E.RepProgress.Read(fid) then return false end
    self.preview={fid=fid,goal=goal,owner=AetherGuideCharDB}
    return true
end
function R:Plan(p)
    if not T:Available() or type(p)~="table" or not valid(p.fid) or not valid(p.goal) or p.goal<2 or p.goal>8 then return end
    local rp,rf=E.RepProgress,E.RepFacts
    local r=rp.Read(p.fid)
    local out={r=r,name=r and r.name or rf.FactionName(p.fid),sources={}}
    if not r then return out end
    out.left=rp.Left(r,p.goal)
    if not out.left or out.left<=0 then return out end
    for _,h in ipairs(rf:RepeatsFor(p.fid,out.name)) do
        if h.items and h.gain then
            local v={h=h,loss={}}
            if h.upTo and r.standing>=h.upTo then v.block="Standing cap reached"
            elseif h.from and r.standing<h.from then v.block="Standing too low"
            else
                v.limit=h.upTo and math.min(h.upTo,p.goal) or p.goal
                local left=rp.Left(r,v.limit)
                v.batch=R.Batch(left,h,available)
            end
            for _,x in ipairs(rf.Effects(h.q)) do
                if x.amount and x.amount<0 then v.loss[#v.loss+1]=x.name.." "..x.amount end
            end
            out.sources[#out.sources+1]=v
        end
    end
    table.sort(out.sources,function(a,b)
        local x,y=a.batch and a.batch.ready or -1,b.batch and b.batch.ready or -1
        if x~=y then return x>y end
        return (a.h.q or 0)<(b.h.q or 0)
    end)
    return out
end
E.ActivityPages.tripStanding=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Collections",function() open("tripAtlas") end)
    if not T:Available() then return end
    load()
    local c=AetherGuideCharDB
    local p=R.preview and R.preview.owner==c and R.preview or c.tripStanding
    local names=E.RepProgress.NAMES
    local function choose(fid,goal)
        return function() if R:Preview(fid,goal) then open("tripStanding") end end
    end
    row("/ag journey trip rep FACTIONID STANDING   /   5 Friendly to 8 Exalted")
    if T.expedition then row("Faction effects and event deadlines",function() open("expStanding") end) end
    local v=R:Plan(p)
    if v then
        row((v.name or "Faction").."   /   "..names[p.goal].."   /   "..(v.left and v.left.." points left" or "Standing unavailable"))
        if p==R.preview then
            row("Save this standing target",function()
                if T:Available() and p==R.preview and p.owner==AetherGuideCharDB then
                    c.tripStanding={fid=p.fid,goal=p.goal}
                    R.preview=nil
                    open("tripStanding")
                end
            end)
            row("Discard preview",function() R.preview=nil;open("tripStanding") end)
        else row("Remove standing target",function() if T:Available() and p==c.tripStanding then c.tripStanding=nil;open("tripStanding") end end) end
        if v.left and v.left>0 then
            if #v.sources==0 then row("No item turn-in found. Check available quests and rewards.") end
            for _,x in ipairs(v.sources) do
                local h,b=x.h,x.batch
                row(h.label.."   /   +"..h.gain.." per batch   /   "..(h.source or "verify"))
                if x.block then row(x.block)
                elseif b then
                    row(b.n.." batches to "..names[x.limit].."   /   "..b.ready.." supplied   /   "..b.extra.." points over")
                    for _,i in ipairs(b.materials) do
                        row(T.craft.Name(i.id).."   /   "..(i.free and (i.free.." free of "..i.carried.."   /   "..i.missing.." missing") or "inventory unknown"))
                    end
                    if x.limit<p.goal then row("Change sources at this standing.") end
                else row("Verify the hand-in amount.") end
                for _,l in ipairs(x.loss) do row("Other standing per turn-in   /   "..l) end
            end
            row("Compare alternatives separately. Verify unlocks and costs before handing in.")
            local shown=0
            for _,q in ipairs(E.RepFacts:QuestsFor(p.fid,v.name)) do
                if q.amount and q.amount>0 and q.q then
                    row("Check quest #"..q.q.."   /   +"..q.amount)
                    shown=shown+1
                    if shown>=3 then break end
                end
            end
        end
    end
    row("Preview a goal")
    local list={}
    for _,f in pairs(E.RepCenter:Factions()) do
        if valid(f.id) and #f.handins>0 then list[#list+1]=f.id end
    end
    table.sort(list)
    for _,id in ipairs(list) do
        local r=E.RepProgress.Read(id)
        local goal=r and math.min(8,r.standing+1) or 5
        row((r and r.name or E.RepFacts.FactionName(id)).." #"..id.."   /   "..names[goal],choose(id,goal))
    end
end
