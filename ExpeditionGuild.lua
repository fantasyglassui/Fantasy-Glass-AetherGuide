-- One local project for the existing guild event. No invitations, inventory
-- mutation, money movement or campaign progress originate here.
local E=AetherGuide
local T=E.ConnectedTrip
local X,S,B=T.expedition,T.social,T.town
local function qty(n) return B.Int(n,9999) and n>0 end
local function reference(r) return B.Text(r,24) and r:match("^[%w_-]+$") end
function X.Balance(project)
    if type(project)~="table" or not B.Int(project.id) or project.id==0 or not qty(project.need)
        or type(project.entries)~="table" or #project.entries>48 then return end
    local b={by={},refs={},due=0,free=project.need,received=0}
    for _,e in ipairs(project.entries) do
        if type(e)~="table" or not reference(e.ref) or b.refs[e.ref] or not qty(e.n) or not B.Text(e.name,88) then return end
        b.refs[e.ref]=true
        local a=b.by[e.name] or {due=0,received=0}
        b.by[e.name]=a
        if e.op=="supply" then
            b.free=b.free-e.n
            a.due=a.due+e.n
        elseif e.op=="delivery" or e.op=="release" then
            a.due=a.due-e.n
            if e.op=="delivery" then
                a.received=a.received+e.n
                b.received=b.received+e.n
            else b.free=b.free+e.n end
        else return end
        if b.free<0 or a.due<0 then return end
    end
    b.due=project.need-b.received-b.free
    return b
end
local function valid(p,e)
    if not p or p.closed or type(e)~="table" or not qty(e.n) then return false end
    if e.op=="request" then return not p.project and B.Int(e.id) and e.id>0 end
    local b=X.Balance(p.project)
    if not b or #p.project.entries>=48 or not reference(e.ref) or b.refs[e.ref] or not B.Text(e.name,88) then return false end
    if e.op~="release" and not S.Members()[e.name] then return false end
    if e.op=="supply" then return e.n<=b.free end
    local a=b.by[e.name]
    return (e.op=="delivery" or e.op=="release") and a and e.n<=a.due
end
local function stage(op,s)
    X.pending=nil
    local p=S:Current()
    local e={op=op}
    if op=="request" then
        local id,n=s:match("^(%d+)%s+(%d+)$")
        e.id,e.n=tonumber(id),tonumber(n)
    else
        e.name,e.ref,e.n=s:match("^(%S+)%s+(%S+)%s+(%d+)$")
        e.n=tonumber(e.n)
    end
    if not valid(p,e) then return false end
    X.pending={event=p,rev=p.rev,entry=e}
    return true,"expGuild"
end
for _,name in ipairs({"request","supply","delivery","release"}) do
    local op=name
    B.commands[op]=function(_,s) return stage(op,s) end
end
function X:Confirm(d)
    local p=S:Current()
    if not d or d~=self.pending or not p or d.event~=p or d.rev~=p.rev or not valid(p,d.entry) then return false end
    local e=d.entry
    if e.op=="request" then p.project={id=e.id,need=e.n,entries={}}
    else table.insert(p.project.entries,e) end
    self.pending=nil
    return S.Changed(p)
end
B.Page("expGuild",function(_,row)
    row("Guild roster, event and sign-ups",function() return "tripGuild" end)
    row("Shared checkpoints and sightings",function() return "expShared" end)
    local p=S:Current()
    if not p then row("Create a private plan   /   Enter time and title",B.Input("event"));return end
    local _,used=S.Count(p)
    row(p.title.."   /   "..p.when..(p.closed and "   /   Canceled" or "   /   Private plan"))
    local rev=p.rev
    for name,a in pairs(p.people) do
        local who=name
        if a.seat then row("Confirmed   /   "..a.seat.."   /   "..name) end
        if not a.seat and used[a.role]>=S.caps[a.role] and a.state=="pending" then
            row("Alternative   /   "..name.."   /   Record as "..a.role.." reserve",function()
                if not S:Act(p,rev,who,"reserve") then return false end
            end)
        elseif a.state~="confirmed" then row(name.."   /   "..a.role.."   /   "..a.state) end
    end
    local b=X.Balance(p.project)
    if b then
        row(("Item #%d   /   %d of %d received   /   %d due   /   %d unassigned"):format(p.project.id,b.received,p.project.need,b.due,b.free))
        for who,a in pairs(b.by) do row(who.."   /   "..a.received.." received   /   "..a.due.." due") end
        if p.closed then row("Settle outstanding commitments before replacing this private plan.")
        else
            row("Enter member, unique reference and quantity for each entry.")
            if b.free>0 then row("Record a promise",B.Input("supply")) end
            if b.due>0 then
                row("Match an actual delivery",B.Input("delivery"))
                row("Release an undelivered promise",B.Input("release"))
            end
        end
        for _,e in ipairs(p.project.entries) do row(e.ref.."   /   "..e.op.."   /   "..e.name.." x"..e.n) end
    elseif p.project then row("Check project data before recording more entries.")
    elseif not p.closed then row("New material request   /   Enter item ID and quantity",B.Input("request")) end
    local d=X.pending
    if d and d.event==p and d.rev==rev then
        local e=d.entry
        row("Confirm "..e.op.."   /   "..(e.name and e.name.."   /   "..e.ref or "#"..e.id).." x"..e.n,function()
            if not X:Confirm(d) then return false end
        end)
        row("Discard entry",function() if d==X.pending then X.pending=nil end end)
    end
end)

-- Receive a short-lived reference only. Ignore titles, coordinates and notes
-- supplied by the sender. Even the numeric cursor can be stale across edits.
function X:Receive(sender,f)
    local guild=S.Guild()
    if not guild or not T:Available() or not B.Text(sender,88) or type(f)~="table" or f[1]~="1"
        or not B.Text(f[2],128) or not B.Text(f[3],160) or not B.Int(tonumber(f[4]),100000) or tonumber(f[4])<1 then return false end
    self.shared={guild=guild,owner=AetherGuideCharDB,at=E.Now(),sender=sender,guide=f[2],key=f[3]}
    return true
end
function X:Match(o)
    if not o or o~=self.shared or not T:Available() or o.owner~=AetherGuideCharDB or o.guild~=S.Guild()
        or not E:GetSetting("guildPushes") or E.Now()<o.at or E.Now()-o.at>600 then return end
    local g=E:GetGuide(o.guide)
    local at
    if g and o.key:sub(1,1)~="#" then
        for i,s in ipairs(g.steps or {}) do
            if E.GuildRoutes.Key(s,i)==o.key then
                if at then return o end
                at=i
            end
        end
    end
    return o,at
end
B.Page("expShared",function(_,row)
    local _,chapter,i=T:Anchor()
    if chapter then row("My return   /   Step "..i) end
    if AetherGuideCharDB.connectedTrip then row("Personal trip remains active") end
    local o,at=X:Match(X.shared)
    local show=E:GetSetting("mapSecrets")~=false
    if o then
        row("Officer reference   /   "..o.sender)
        row(not show and "Checkpoint hidden" or not at and "No unique local match. Check the guide version."
            or (o.guide==(chapter and chapter.id) and "Same chapter" or "Different chapter").."   /   Local step "..at)
        row("Dismiss checkpoint",function() if X.shared==o then X.shared=nil end end)
    else row("No recent checkpoint to compare.") end
    if not show or not E:GetSetting("guildRares") then row("Guild sightings hidden");return end
    local guild,now=S.Guild(),E.Now()
    if not guild then return end
    for npc,e in pairs(E.RareWatch:Log()) do
        local r=type(e)=="table" and e.report
        if type(r)=="table" and r.guild==guild and type(r.at)=="number" and B.Text(r.by,88) and B.Int(npc)
            and now>=r.at and now-r.at<=600 then
            row("Report only   /   #"..npc.."   /   "..r.by.."   /   "..(r.kind=="K" and "Down" or "Seen").."   /   "..math.floor(now-r.at).."s ago")
        end
    end
end)
E:RegisterCallback("SETTING_CHANGED",function(k) if k=="guildPushes" then X.shared=nil end end)
