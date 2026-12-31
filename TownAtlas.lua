-- A local, ordered itinerary. Searching and editing never touch the campaign.
local E=AetherGuide
local T=E.ConnectedTrip
local B={commands={},limit=8}
T.town=B
function B.Int(n,max)
    return type(n)=="number" and n>=0 and n%1==0 and n<=(max or 999999999)
end
function B.Text(s,len)
    return type(s)=="string" and #s<=(len or 64) and s:find("%S") and not s:find("[%c|]")
end
function B:State()
    local c=AetherGuideCharDB
    if not c or not T:Available() then return end
    if not c.townPlan then c.townPlan={v=1,stops={},layer="All",page=1} end
    local p=c.townPlan
    if type(p)=="table" and p.v==1 and type(p.stops)=="table" and #p.stops<=self.limit
        and B.Int(p.page,9999) and p.page>0 and B.Text(p.layer,16)
        and (not p.query or B.Text(p.query)) then
        for _,s in ipairs(p.stops) do
            if type(s)~="table" or not B.Int(s.npc) or not B.Text(s.purpose,150) then return end
        end
        if p.loop then
            local l=p.loop
            if type(l)~="table" or (l.name~="Mining" and l.name~="Herbalism") or not B.Int(l.total,240)
                or not B.Int(l.back,240) or not B.Int(l.buffer,240) or l.total<=l.back+l.buffer then return end
        end
        if p.assignment and (type(p.assignment)~="table" or not B.Text(p.assignment.name)
            or not B.Int(p.assignment.id) or not B.Int(p.assignment.count)) then return end
        if p.prof and not B.Text(p.prof,32) then return end
        if p.sale and type(p.sale)~="table" then return end
        if p.values then
            if type(p.values)~="table" then return end
            for id,v in pairs(p.values) do if not B.Int(id) or not B.Int(v) then return end end
        end
        return p
    end
end
-- Open the normal input box with a local command prefix only. The
-- player supplies the arguments and submits it. Never send chat.
function B.Input(prefix)
    if ChatFrame_OpenChat then
        return function()
            ChatFrame_OpenChat("/ag journey trip "..prefix.." ")
            return true
        end
    end
end
function B:Command(op,a)
    local p=self:State()
    if not p or #a>150 or a:find("[%c|]") then return false end
    if T:RunHeld() then return op=="group" and a=="","tripRecover" end
    return self.commands[op](p,a)
end
-- Every clickable row belongs to one render, one character and one anchor.
function B.Page(name,build)
    E.ActivityPages[name]=function(_,rows,open)
        local p=B:State()
        if not p then rows[1]={text="Check saved plans after combat."};return end
        local c,anchor,trip=AetherGuideCharDB,T:Anchor(),AetherGuideCharDB.connectedTrip
        local rev=p.rev
        local function row(text,fn)
            local function click()
                if not T:Available() or c~=AetherGuideCharDB or B:State()~=p or rev~=p.rev
                    or anchor~=T:Anchor() or trip~=c.connectedTrip or T:RunHeld() then
                    E:Print(E.L["Plan changed. Review Journey again."])
                    return
                end
                local page=fn()
                if page==false then E:Print(E.L["This choice changed. Review the current plan."]) end
                if page~=true then open(page or name) end
            end
            rows[#rows+1]={text=text,onClick=fn and click or nil}
        end
        if T:RunHeld() then
            rows[1]={text="Review the saved dungeon return first",onClick=function() open("tripRecover") end}
            return
        end
        if name=="expeditions" then row("Back to Journey plans",function() return "trip" end)
        elseif name:sub(1,3)=="exp" then row("Group adventures",function() return "expeditions" end)
        elseif name~="tripTown" then row("Back to town planner",function() return "tripTown" end) end
        build(p,row,trip)
    end
end
B.commands.town=function(_,a) return a=="","tripTown" end
local function data()
    E.ProfData:Ensure()
    return E.ProfData.data
end
local function side() return UnitFactionGroup and E.Plain(UnitFactionGroup("player")) end
local function active()
    local t=AetherGuideCharDB.connectedTrip
    return t and t.town
end
function B:Edit(p)
    if p~=self:State() or active() or T:RunHeld() then return false end
    p.rev=(tonumber(p.rev) or 0)+1
    p.order=(tonumber(p.order) or 0)+1
    return true
end
function B:Search(p,query)
    if not B.Text(query) or p~=self:State() then return false end
    p.query,p.page=query,1
    p.rev=(tonumber(p.rev) or 0)+1
    self.results=nil
    return true
end
B.commands.recipe=function(p,a) return B:Search(p,a),"townRecipes" end
local function point(n)
    return n and B.Int(n.map,99999) and n.map>0 and type(n.x)=="number" and n.x>0 and n.x<100
        and type(n.y)=="number" and n.y>0 and n.y<100 and (n.side=="Both" or n.side==side())
end
function B:Stop(s)
    if type(s)~="table" or not B.Int(s.npc) or not B.Text(s.purpose,150) then return end
    local n=(E.ProfData.data.npcs or {})[s.npc]
    if not point(n) or n.map~=s.map or n.x~=s.x or n.y~=s.y then return end
    return {map=n.map,x=n.x/100,y=n.y/100,name=n.name,zone=n.zone,detail=s.purpose}
end
function B:Add(p,npc,purpose,kind)
    local n=E.ProfData.data.npcs[npc]
    if not point(n) or not B.Text(purpose,150) or #p.stops>=self.limit then return false end
    for _,s in ipairs(p.stops) do if s.npc==npc and s.purpose==purpose then return false end end
    if not self:Edit(p) then return false end
    table.insert(p.stops,{npc=npc,purpose=purpose,kind=kind,map=n.map,x=n.x,y=n.y})
    return "tripTown"
end
local function key(p) return "town:"..tostring(p.order or 0) end
function B:Current(id)
    local p=self:State()
    local t=AetherGuideCharDB and AetherGuideCharDB.connectedTrip
    if not p or not t or not t.town or t.outing~=id or id~=key(p) or not T:Owns(t) then return end
    return self:Stop(p.stops[1])
end
function B:Begin(p)
    local c=AetherGuideCharDB
    local anchor=T:Anchor()
    if not anchor or p~=self:State() or c.connectedTrip or T:RunHeld() or T.partner.plan or E:IsPaused()
        or E.MyPins.target or not self:Stop(p.stops[1]) then return false end
    c.connectedTrip={v=1,project="visit",anchor=anchor,town=true,outing=key(p)}
    E:SetPaused(true)
    return true
end
function B:Leave(p,t,done)
    if not t or not t.town or p~=self:State() or t.outing~=key(p) or T:RunHeld() or not T:Owns(t)
        or (done and not self:Stop(p.stops[1])) then return false end
    if not done or #p.stops==1 then
        if not T:Finish(t,true) then return false end
        if done then table.remove(p.stops,1) end
        return "journey"
    end
    if T.target and E.MyPins.target==T.target then E.MyPins:Stop() end
    T.target=nil
    table.remove(p.stops,1)
    p.rev=p.rev+1
    p.order=p.order+1
    t.outing=key(p)
    E.CampaignJourney:Refresh()
    return "tripTown"
end
B.commands.note=function(p,a)
    local i,text=a:match("^(%d+) +(.+)$")
    local s=p.stops[tonumber(i)]
    if not s or not B.Text(text,90) then return false end
    if text=="-" then s.note=nil else s.note=text end
    s.at=E.Now()
    return true,"townJournal"
end
local function switch(p,n)
    local a,b=p.stops[n-1],p.stops[n]
    if not a or not b or a.fixed or b.fixed or not B:Edit(p) then return false end
    p.stops[n-1],p.stops[n]=b,a
end
B.Page("townJournal",function(p,row)
    row("Zone journal   /   Personal observations only")
    row("/ag journey trip note NUMBER TEXT   /   Use - to clear",B.Input("note"))
    for i,s in ipairs(p.stops) do
        local v=B:Stop(s)
        row(i..". "..(v and ((v.zone or "Map "..v.map).."   /   "..v.name) or "Check source"))
        row(B.Text(s.note,90) and s.note or "No personal observation")
    end
    row("Return to recipe results",function() return "townRecipes" end)
end)
local function source(row,p,r,d)
    local sources=E.RecipeSources.Sources(d,r.spell,r.item,side())
    local found={}
    local function add(id,kind)
        local n=d.npcs[id]
        if found[id] or not point(n) then return end
        found[id]=true
        row("Add "..kind.."   /   "..n.name.."   /   "..(n.zone or n.map),function()
            return B:Add(p,id,r.name,kind)
        end)
    end
    if #sources==0 then row("Source unverified. Check the profession window.") end
    for _,s in ipairs(sources) do
        row((s.sure and "" or "Verify   /   ")..s.text)
        if s.kind=="vendor" and s.sure and not s.other then add(s.npc,"Vendor") end
        local trainer=d.recipeTrainers[r.spell]
        if s.kind=="trainer" and trainer then
            for _,id in ipairs(trainer.npcs or {}) do add(id,"Trainer") end
        end
    end
end
B.Page("townRecipes",function(p,row)
    row("Search   /   /ag journey trip recipe NAME",B.Input("recipe"))
    if not p.query then return end
    local d=data()
    if not B.results or B.results.p~=p or B.results.query~=p.query or B.results.data~=d then
        B.results={p=p,query=p.query,data=d,list=E.RecipeSources.Find(d,p.query)}
    end
    local list=B.results.list
    row(p.query.."   /   "..#list.." matches   /   Page "..p.page)
    row("Zone journal",function() return "townJournal" end)
    if p.page>1 then row("Previous results",function() p.page=p.page-1 end) end
    for i=1+(p.page-1)*6,math.min(#list,p.page*6) do
        local r=list[i]
        row(r.name.."   /   Review sources",function()
            B.selected={owner=p,query=p.query,result=r}
            return "townSource"
        end)
    end
    if p.page*6<#list then row("Next results",function() p.page=p.page+1 end) end
end)
B.Page("townSource",function(p,row)
    row("Back to recipe results",function() return "townRecipes" end)
    local v=B.selected
    if v and v.owner==p and v.query==p.query then
        row(v.result.name.."   /   Verify stock, skill and price")
        source(row,p,v.result,data())
    end
end)
-- Optimize only a player-reviewed list of independent local vendor stops.
-- The yardage is straight-line, never an assertion of a safe walking path.
function B:Order(p)
    if active() or #p.stops<2 or E:IsHardcoreProfile() then return end
    local map,x,y,w,h=E.TownVisit.Here()
    if not (map and x and y and w and h) then return end
    local start={x=x,y=y}
    local at,original=start,0
    for _,s in ipairs(p.stops) do
        if s.fixed or s.kind~="Vendor" or not self:Stop(s) or s.map~=map then return end
        original=original+E.TownVisit.Dist(at,s,w,h)
        at=s
    end
    local list,yards=E.TownVisit.Order(start,p.stops,w,h)
    if yards+1>=original then return end
    local names={}
    for i,s in ipairs(list) do names[i]=self:Stop(s).name end
    return list,table.concat(names," > "),math.floor(original-yards)
end
B.Page("tripTown",function(p,row,t)
    row("Return to Journey plans",function() return "trip" end)
    local anchor,g,i=T:Anchor()
    row(anchor and ("Leveling   /   "..g.title.."   /   Step "..i) or "Select a campaign step before departure.")
    row("Atlas   /   "..(p.query or "Search for a recipe"),function() return "townRecipes" end)
    row("Character   /   "..E.LevelingProfiles:Current().name,function() return "townCharacter" end)
    row("Workshop   /   Orders and gathering",function() return "townWorkshop" end)
    row("Economy   /   Spending and forecasts",function() return "townEconomy" end)
    row("Zone journal   /   Correct an observation",function() return "townJournal" end)
    if #p.stops==0 then row("Add a verified vendor or trainer from recipe sources.");return end
    data()
    row("Show "..p.layer.."   /   Change layer",function()
        p.layer=({All="Vendor",Vendor="Trainer",Trainer="All"})[p.layer] or "All"
    end)
    row(#p.stops.." planned stops   /   Filtering keeps the full order")
    for i,s in ipairs(p.stops) do
        local at=i
        local v=B:Stop(s)
        if p.layer=="All" or s.kind==p.layer then
            row(at..". "..(v and ("%s   /   %s   %.1f, %.1f"):format(v.name,v.zone or v.map,s.x,s.y) or "Source changed. Review required."))
            row(s.purpose..(s.fixed and "   /   Locked" or ""))
            if not active() then
                row(s.fixed and "Unlock stop" or "Lock stop",function()
                    if p.stops[at]~=s or not B:Edit(p) then return false end
                    s.fixed=not s.fixed
                end)
                if not s.fixed then
                    if at>1 and not p.stops[at-1].fixed then row("Move earlier",function() return switch(p,at) end) end
                    row("Remove stop",function()
                        if p.stops[at]~=s or not B:Edit(p) then return false end
                        table.remove(p.stops,at)
                    end)
                end
            end
        end
    end
    local proposal,names,saving=B:Order(p)
    if proposal then
        row("Alternative   /   "..names)
        row("Accept order   /   About "..saving.." yd less in straight lines",function()
            local fresh=B:Order(p)
            if not fresh then return false end
            for i,v in ipairs(proposal) do if fresh[i]~=v then return false end end
            if not B:Edit(p) then return false end
            p.stops=fresh
        end)
    end
    row("Confirm access and costs. Directions require a verified local position. Choose any transport yourself.")
    if t and t.town and T:Owns(t) then
        local v=B:Current(t.outing)
        if v then
            row("Current   /   "..v.name.."   /   "..v.detail)
            if not E:IsHardcoreProfile() and not E.MyPins.target then
                row("Point to this local stop",function() return T.atlas:Navigate(t) and "tripTown" or false end)
            end
            row("Confirm visit only",function() return B:Leave(p,t,true) end)
        end
        row("Pause stops and resume leveling",function() return B:Leave(p,t,false) end)
    elseif anchor and not t then
        row("Pause chapter and start itinerary",function() return B:Begin(p) and "tripTown" or false end)
    else row("Return from the current detour before starting another.") end
end)
E:OnGameEvent("PLAYER_LOGOUT","TownAtlas",function() B.results=nil;B.selected=nil end)
