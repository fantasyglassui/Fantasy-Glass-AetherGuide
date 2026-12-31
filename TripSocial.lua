-- A private copy of a five-person plan. The organizer enters offers agreed in
-- chat. No invitations, officer permissions or broadcast are implied.
local E=AetherGuide
local T=E.ConnectedTrip
local S={caps={tank=1,healer=1,damage=3}}
T.social=S
local function plain(fn,...)
    if not fn then return end
    local ok,x=pcall(fn,...)
    if ok then return E.Plain(x) end
end
local function clean(v,max)
    return type(v)=="string" and #v<=max and v:find("%S") and not v:find("[|%c]")
end
local function guild()
    local name=E.Social and E.Social:GuildName()
    local realm=E.RealmKey()
    if clean(name,96) and realm~="realm" then return realm.."/"..name end
end
local function members()
    local n=plain(GetNumGuildMembers)
    local list={}
    if type(n)~="number" or not GetGuildRosterInfo then return list end
    for i=1,math.min(n,1000) do
        local name,_,_,level,_,zone,_,_,online=GetGuildRosterInfo(i)
        name=E.Plain(name)
        if clean(name,88) then list[name]={online=E.Plain(online)==true,zone=E.Plain(zone),level=E.Plain(level)} end
    end
    return list
end
local function friends()
    local api=C_FriendList
    local modern=api and api.GetNumFriends and api.GetFriendInfoByIndex
    local n=plain(modern and api.GetNumFriends or GetNumFriends)
    if type(n)~="number" or not (modern or GetFriendInfo) then return end
    local list={}
    for i=1,math.min(n,200) do
        local name,level,zone,on
        if modern then
            local d=api.GetFriendInfoByIndex(i)
            if type(d)=="table" then name,level,zone,on=d.name,d.level,d.area,d.connected end
        else
            local nm,lv,_,z,live=GetFriendInfo(i)
            name,level,zone,on=nm,lv,z,live
        end
        name=E.Plain(name)
        if E.Plain(on) and clean(name,88) then
            list[#list+1]={name=name,zone=E.Plain(zone),level=E.Plain(level)}
        end
    end
    return list
end
local function current()
    if not T:Available() then return end
    local p=AetherGuideCharDB.tripSeats
    if type(p)~="table" or not p.guild or p.guild~=guild() or type(p.people)~="table"
        or type(p.rev)~="number" or not clean(p.title,70) or not clean(p.when,32) then return end
    local n=0
    for key,a in pairs(p.people) do
        n=n+1
        if n>20 or not clean(key,88) or type(a)~="table" or not S.caps[a.role]
            or (a.seat and not S.caps[a.seat]) or not clean(a.state,24) then return end
    end
    return p
end
local function changed(p)
    p.rev=p.rev+1
    p.at=E.Now()
    E:FireEvent("TRIP_SOCIAL_CHANGED")
    return true
end
S.Members,S.Guild,S.Changed=members,guild,changed
function S:Current() return current() end
function S:Draft(title,when)
    if not T:Available() or not clean(title,70) or not clean(when,32) then return false end
    local id=guild()
    if not id then return false end
    local c=AetherGuideCharDB
    local p=current()
    if p and not p.closed and title~=p.title then return false end
    if p and not p.closed and when==p.when then return false end
    self.draft={title=title,when=when,guild=id,prior=c.tripSeats,rev=p and p.rev,owner=c}
    return true
end
function S:Save(d)
    if not d or self.draft~=d or not T:Available() or d.owner~=AetherGuideCharDB or d.guild~=guild()
        or d.prior~=AetherGuideCharDB.tripSeats then return false end
    local p=current()
    if (p and p.rev)~=d.rev then return false end
    if p and not p.closed then
        for _,a in pairs(p.people) do a.state="reconfirm";a.seat=nil end
        p.when=d.when
    else
        p={title=d.title,when=d.when,rev=0,people={},guild=d.guild}
        AetherGuideCharDB.tripSeats=p
    end
    self.draft=nil
    return changed(p)
end
function S.Count(p)
    local used={tank=0,healer=0,damage=0}
    local n=0
    for _,a in pairs(p.people) do
        if a.seat and used[a.seat] then used[a.seat]=used[a.seat]+1;n=n+1 end
    end
    return n,used
end
function S:Offer(p,revision,name,role)
    if not p or p~=current() or p.closed or p.rev~=revision or not self.caps[role] or not clean(name,88) then return false end
    local roster=members()
    if not roster[name] then return false end
    local a=p.people[name]
    if a and a.role==role and a.state~="reconfirm" then return true end
    if not a then
        local n=0
        for _ in pairs(p.people) do n=n+1 end
        if n>=20 then return false end
        a={}
        p.people[name]=a
    end
    a.role=role
    a.state="pending"
    return changed(p)
end
function S:Act(p,revision,who,op)
    if not p or p~=current() or p.rev~=revision or p.closed then return false end
    if op=="cancel" then p.closed=true;p.people={};return changed(p) end
    local a=p.people[who]
    if not a then return false end
    if op=="withdraw" then p.people[who]=nil;return changed(p) end
    if not members()[who] then return false end
    if op=="ask" and a.state=="reserve" then a.state="reconfirm";return changed(p) end
    if a.state~="pending" then return false end
    if op=="reserve" and not a.seat then a.state="reserve";return changed(p) end
    if op~="confirm" or not self.caps[a.role] then return false end
    local _,used=S.Count(p)
    if a.seat~=a.role and used[a.role]>=self.caps[a.role] then return false end
    a.seat=a.role
    a.state="confirmed"
    return changed(p)
end
local function ordered(t)
    local keys={}
    for k in pairs(t) do keys[#keys+1]=k end
    table.sort(keys)
    return keys
end
local function actions(rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local function act(fn)
        return function()
            if not fn() then E:Print(E.L["The roster, time or seat changed. Review the current plan."]) end
            open("tripGuild")
        end
    end
    return row,act
end
E.ActivityPages.tripSocial=function(_,rows,open)
    local row=actions(rows,open)
    row("Journey and partner agreements",function() open("trip") end)
    if not T:Available() then return end
    row("Private guild planner",function() open("tripGuild") end)
    local p=T.partner
    row(p:Check() and "Meeting notes enabled for this pair" or "No active meeting access")
    if p.plan then row("Current offer   /   "..p.plan.label.."   /   "..p.plan.state) end
    if T.safety.hold then row(T.safety.hold) end
    if p.session then row("Stop meeting notes",function() p:Revoke();open("tripSocial") end) end
    local zone=plain(GetRealZoneText)
    local list=friends()
    row(list and "Friends online   /   "..#list or "Friend list unavailable")
    if list then
        table.sort(list,function(a,b)
            if zone and (a.zone==zone)~=(b.zone==zone) then return a.zone==zone end
            return a.name<b.name
        end)
        for i=1,math.min(10,#list) do
            local f=list[i]
            row(f.name.."   /   "..(f.level or "?").."   /   "..(f.zone or "zone unknown"))
        end
    end
    row("Online status does not establish availability. Ask before traveling.")
    if guild() then
        local all=members()
        local online,here=0,0
        for _,v in pairs(all) do if v.online then
            online=online+1
            if zone and v.zone==zone then here=here+1 end
        end end
        row(next(all) and ("Guild roster   /   "..online.." online   /   "..here.." in this zone") or "Roster unavailable")
    else row("No verified guild. Solo and partner plans remain available.") end
    row("Refresh local lists",function() open("tripSocial") end)
end
E.ActivityPages.tripGuild=function(_,rows,open)
    local row,act=actions(rows,open)
    row("Friends and party",function() open("tripSocial") end)
    if not T:Available() or not guild() then row("No verified guild roster.");return end
    if T.expedition then row("Seat alternatives and guild project",function() open("expGuild") end) end
    row("Private notes only. Confirm offers in chat. No messages or invitations are sent.")
    row("/ag journey trip event Fri-19:30 Deadmines")
    local p,d=current(),S.draft
    if d and d.owner==AetherGuideCharDB and d.guild==guild() then
        if p and not p.closed then row("Move from "..p.when.." to "..d.when.."   /   All replies need reconfirmation.")
        elseif d.prior then row("This replaces the previous private plan.") end
        row("Save "..d.title.."   /   "..d.when,act(function() return S:Save(d) end))
        row("Discard draft",act(function() S.draft=nil;return true end))
    end
    if not p then return end
    if p.closed then row(p.title.." canceled. Check outstanding personal orders.");return end
    local revision=p.rev
    local n,used=S.Count(p)
    row(p.title.."   /   "..p.when.."   /   "..n.." of 5 confirmed   /   Revision "..revision)
    row(("Open   /   Tank %d   /   Healer %d   /   Damage %d"):format(1-used.tank,1-used.healer,3-used.damage))
    if T.plans then
        row("Review group briefing",function() if T.plans:Brief(p,revision) then open("tripBrief") end end)
    end
    row("Change time with the same title. Confirm new replies against the current time.")
    local roster=members()
    local function edit(name,op) return act(function() return S:Act(p,revision,name,op) end) end
    for _,name in ipairs(ordered(p.people)) do
        local a=p.people[name]
        row(name.."   /   "..a.role.."   /   "..a.state..(roster[name] and "" or "   /   Verify roster"))
        if a.seat and a.seat~=a.role then row("Confirming releases "..a.seat..". Existing seat held until then.") end
        if roster[name] and a.state=="pending" then
            if used[a.role]<S.caps[a.role] or a.seat==a.role then row("Confirm "..name,edit(name,"confirm"))
            elseif not a.seat then row("Record as reserve   /   "..name,edit(name,"reserve")) end
        end
        if a.state=="reserve" and used[a.role]<S.caps[a.role] then row("Seat open. Ask "..name.." to confirm again.",edit(name,"ask")) end
        row("Withdraw "..name,edit(name,"withdraw"))
    end
    row("/ag journey trip offer REVISION ROLE NAME   /   tank, healer or damage")
    local function offer(name,role) return act(function() return S:Offer(p,revision,name,role) end) end
    local function selectMember(name) return function() S.selected=name;open("tripGuild") end end
    if S.selected and roster[S.selected] then
        for _,role in ipairs({"tank","healer","damage"}) do
            row("Record "..S.selected.." as "..role,offer(S.selected,role))
        end
    end
    local i=0
    for _,name in ipairs(ordered(roster)) do
        if roster[name].online or p.people[name] then
            row("Choose "..name,selectMember(name))
            i=i+1
            if i>=20 then break end
        end
    end
    if S.cancel==p and S.cancelRev==revision then
        row("Confirm cancellation and clear seats",edit(nil,"cancel"))
    else row("Review cancellation",function() S.cancel=p;S.cancelRev=revision;open("tripGuild") end) end
end
function S:Command(op,a)
    if op=="event" then
        local when,title=a:match("^(%S+)%s+(.+)$")
        return self:Draft(title,when)
    end
    local rev,role,name=a:match("^(%d+)%s+(%S+)%s+(.+)$")
    return self:Offer(current(),tonumber(rev),name,role)
end
local function reset()
    S.draft=nil;S.cancel=nil;S.selected=nil
    E:FireEvent("TRIP_SOCIAL_CHANGED")
end
E:OnGameEvent("PLAYER_GUILD_UPDATE","TripSocial",reset)
E:OnGameEvent("PLAYER_LOGOUT","TripSocial",reset)
