-- Private agenda. Appointments use realm calendar dates. Reset evidence
-- comes from the game, never from a computed weekday or a changed clock.
local E=AetherGuide
local T,P=E.ConnectedTrip,E.JourneyGoals
local A={commands={}}
P.agenda=A
function A.int(n,lo,hi)
    return type(n)=="number" and n>=lo and n<=hi and n%1==0
end
function A.clean(s,n)
    return type(s)=="string" and #s<=n and s:find("%S") and not s:find("[%c|]")
end
local function stamp(y,m,d,h,i)
    if not A.int(y,2000,2199) or not A.int(m,1,12) or not A.int(h,0,23) or not A.int(i,0,59) then return end
    local leap=y%4==0 and y~=2100
    if not A.int(d,1,({31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31})[m]) then return end
    return ("%04d-%02d-%02d %02d:%02d"):format(y,m,d,h,i)
end
local function calendar()
    local fn=C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
    if not fn then return end
    local ok,x=pcall(fn)
    if ok and type(x)=="table" then return stamp(E.Plain(x.year),E.Plain(x.month),E.Plain(x.monthDay),E.Plain(x.hour),E.Plain(x.minute)) end
end
local function appointment(x)
    return type(x)=="table" and A.clean(x.title,70) and A.clean(x.host,60)
        and A.clean(x.start,16) and A.clean(x.finish,16) and A.clean(x.role,12)
        and A.int(x.edition,1,99999999)
end
local function period(x)
    return type(x)=="table" and A.clean(x.id,70) and A.int(x.edge,1,9999999999)
        and A.clean(x.name,100) and (x.done==nil or A.int(x.done,0,x.edge))
end
local function validCycle(x)
    if type(x)~="table" or not period(x.current) or type(x.history)~="table" or #x.history>8 then return end
    for _,old in ipairs(x.history) do if not period(old) then return end end
    local p=x.pending
    return p==nil or (type(p)=="table" and period(p.before) and period(p.after)
        and p.before.edge<p.after.edge and p.before.id~=p.after.id
        and (x.current.id==p.before.id or x.current.id==p.after.id))
end
function A:State()
    if not T:Available() or not P:Book() then return end
    local s=AetherGuideCharDB.longPlans
    if s==nil then return {v=1,rev=0} end
    if type(s)~="table" or s.v~=1 or not self.int(s.rev,1,99999998)
        or s.meeting~=nil and not appointment(s.meeting)
        or s.week~=nil and (not validCycle(s.week) or s.week.key~="week")
        or s.raid~=nil and (not validCycle(s.raid) or not self.clean(s.raid.key,80) or s.raid.key=="week")
        or self.validOuting and not self.validOuting(s)
        or self.validReturn and not self.validReturn(s) then return end
    return s
end
function A:Save(s)
    if not T:Available() or (AetherGuideCharDB.longPlans and AetherGuideCharDB.longPlans~=s) then return false end
    s.rev=s.rev+1
    AetherGuideCharDB.longPlans=s
    E:FireEvent("PLANS_CHANGED")
    return true
end
-- Stale page actions must not act for a new character, trip or primary.
function A:Page(rows,open,page)
    local function row(label,fn) rows[#rows+1]={text=label,onClick=fn} end
    local function go(name) return function() open(name) end end
    row("Long-term plans",go("plans"))
    local s=self:State()
    if not s then row("Review plans outside combat. Existing data retained.");return end
    local c,rev,book,anchor=AetherGuideCharDB,s.rev,P:Book().rev,T:Anchor()
    local function act(fn)
        return function()
            local now=self:State()
            if now and c==AetherGuideCharDB and now.rev==rev and P:Book().rev==book and anchor==T:Anchor() then
                local dest=fn()
                if type(dest)=="string" then open(dest);return end
            end
            open(page)
        end
    end
    local function input(cmd)
        return function() if T:Available() and ChatFrame_OpenChat then ChatFrame_OpenChat("/ag plans "..cmd.." ") end end
    end
    return s,row,act,go,input
end
local function boundary(key)
    local now=E.Now()
    if not A.int(now,1,9999999999) then return end
    if key=="week" then
        local fn=C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
        if not fn then return end
        local ok,left=pcall(fn)
        left=ok and E.Plain(left)
        if A.int(left,1,691200) then return now+left,"week/"..(now+left) end
    else
        local g=P.raids:Find(key)
        if g then return P.raids:Reset(g) end
    end
end
local function clone(p) return {id=p.id,name=p.name,edge=p.edge,done=p.done} end
-- The journal survives either write order at logout. Replaying an
-- interrupted change consumes only the captured boundary for this source.
function A.Recover(x)
    if not validCycle(x) or not x.pending then return false end
    local p=x.pending
    if not x.history[1] or x.history[1].id~=p.before.id then
        table.insert(x.history,1,clone(p.before))
        x.history[9]=nil
    end
    if x.current.id==p.before.id then x.current=clone(p.after) end
    x.pending=nil
    return true
end
function A:Cycle(kind,key,name)
    local s=self:State()
    if not s or s[kind] or (kind~="week" and kind~="raid") or (kind=="week")~=(key=="week")
        or not self.clean(name,100) then return false end
    local edge,id=boundary(key)
    if not edge or not id then return false end
    s[kind]={key=key,current={edge=edge,id=id,name=name},history={}}
    return self:Save(s)
end
function A:Refresh(kind,stage)
    local s=self:State()
    local x=s and (kind=="week" or kind=="raid") and s[kind]
    if not x then return false end
    if self.Recover(x) then return self:Save(s) end
    local old=x.current
    if E.Now()<old.edge then return false end
    local edge,id=boundary(x.key)
    if not id or id==old.id or edge<=old.edge+60 then return false end
    x.pending={before=clone(old),after={edge=edge,id=id,name=old.name}}
    if not stage then self.Recover(x) end
    return self:Save(s)
end
function A:Mark(kind)
    local s=self:State()
    local x=s and (kind=="week" or kind=="raid") and s[kind]
    if not x or x.pending or x.current.done or E.Now()>=x.current.edge then return false end
    local edge,id=boundary(x.key)
    if not id or (kind=="raid" and id~=x.current.id) or math.abs(edge-x.current.edge)>60 then return false end
    x.current.done=E.Now()
    return self:Save(s)
end
-- The guild roster remains owned by TripSocial. A revision requires a
-- fresh local decision, even if the player kept the same role.
function A:Status(m)
    if m.closed then return "Canceled" end
    if m.guild then
        local p=T.social:Current()
        if not p or p.closed or p.guild~=m.guild or p.title~=m.title then return "Guild plan unavailable or closed" end
        if p.rev~=m.source or p.when~=m.when then return "Guild plan changed. Review the new time and role." end
    end
    local now=calendar()
    if not now then return "Verify realm date and time" end
    if now>=m.finish then return "Past commitment. Attendance unknown." end
    if not m.accepted then return "Reconfirm time and role" end
    return now>=m.start and "In the agreed window" or "Accepted"
end
function A:Meeting(text,guild)
    if not self:State() or not self.clean(text,200) then return end
    local y,m,d,h,i,u,v,host,role,title=text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d) (%d%d):(%d%d) (%S+) (%S+) (.+)$")
    if not y or not self.clean(host,60) or not self.clean(title,70) or not T.social.caps[role] then return end
    local start=stamp(tonumber(y),tonumber(m),tonumber(d),tonumber(h),tonumber(i))
    local finish=stamp(tonumber(y),tonumber(m),tonumber(d),tonumber(u),tonumber(v))
    if not start or not finish or start>=finish then return end
    local s=self:State()
    local x={start=start,finish=finish,host=host,role=role,title=title,edition=s.rev+1}
    if guild then
        local p=T.social:Current()
        if not p or p.closed or p.when~=start or p.title~=title then return end
        x.guild,x.source,x.when=p.guild,p.rev,p.when
    end
    self.proposal={c=AetherGuideCharDB,rev=s.rev,m=x}
    return "agenda"
end
function A:Accept(d)
    local s=self:State()
    if not s or not d or d~=self.proposal or d.c~=AetherGuideCharDB or d.rev~=s.rev then return false end
    local status=self:Status(d.m)
    if status~="Reconfirm time and role" and status~="Verify realm date and time" then return false end
    s.meeting=d.m
    s.meeting.accepted=true
    self.proposal=nil
    return self:Save(s)
end
function A.Fit(minutes,out,task,wait,back,margin)
    local _,total=P.Fits(minutes,out,task,wait,back)
    if not total or not A.int(margin,0,1440) then return end
    return total+margin<=minutes,minutes-total-margin
end
function A.commands.meet(text) return A:Meeting(text) end
function A.commands.guildmeet(text) return A:Meeting(text,true) end
function A.commands.agenda() return "agenda" end
function A.commands.weekly(text)
    if A:Cycle("week","week",text) then return "agenda" end
    E:Print(E.L["Check weekly reset data, existing reminder and task name."])
    return "agenda"
end
local function show(row,m)
    row(m.title.."   /   "..m.role.." with "..m.host.."   /   Revision "..m.edition)
    row(m.start.." to "..m.finish:sub(12).." realm time   /   "..A:Status(m))
end
function A:Summary(row,go)
    local s=self:State()
    if not s then return end
    local m=s.meeting
    if m and not m.closed then
        local status=self:Status(m)
        if status=="Accepted" or status=="In the agreed window" then show(row,m)
        else row(status,go("agenda")) end
    end
    row("Commitments and personal reset history",go("agenda"))
    row("Shared outing and supplies",go("outing"))
end
function A:Watch(row,open,b)
    local s=self:State()
    if not s then return end
    if s.raid then row("Review raid preparation cycle",function() open("agenda") end);return end
    local edge,id=boundary(b.key)
    if edge and id then
        row("Repeat my preparation check each new saved instance",function()
            local _,fresh=boundary(b.key)
            if P.raids.card==b and fresh==id and self:Cycle("raid",b.key,b.g.dungeon) then open("agenda") end
        end)
    end
end
local function cycleRows(kind,x,row,act)
    local name=kind=="week" and "Weekly" or "Raid preparation"
    row(name.."   /   "..x.current.name)
    local edge,id=boundary(x.key)
    if E.Now()>=x.current.edge or x.pending then
        row("Previous period ended. Waiting for a verified new period.")
    elseif not id or math.abs(edge-x.current.edge)>60 or kind=="raid" and id~=x.current.id then
        row(kind=="raid" and "Check lockout" or "Check weekly reset")
    elseif x.current.done then row("Player marked this period complete")
    else row("Mark preparation complete for this period",act(function() A:Mark(kind) end)) end
    for _,p in ipairs(x.history) do
        local label=date and date("%Y-%m-%d",p.edge) or tostring(p.edge)
        row("Prior period ending "..label.."   /   "..(p.done and "Player marked" or "No completion recorded"))
    end
    row("Review removing "..name,act(function() A.remove=x end))
    if A.remove==x then
        row("Delete this reminder and its history",act(function()
            local data=A:State()
            if data[kind]==x then data[kind]=nil;A.remove=nil;A:Save(data) end
        end))
    end
end
E.ActivityPages.agenda=function(_,rows,open)
    if A:State() then
        A:Refresh("week")
        local data=A:State()
        if data and data.raid then E:LoadEndgame();A:Refresh("raid") end
    end
    local s,row,act,go,input=A:Page(rows,open,"agenda")
    if not s then return end
    row("Session time and spending",go("planWeek"))
    local d=A.proposal
    if d and d.c==AetherGuideCharDB and d.rev==s.rev then
        row(s.meeting and "Review replacement. This retires the prior reminder." or "Review personal commitment")
        show(row,d.m)
        row("Accept time and role privately",act(function()
            if not A:Accept(d) then E:Print(E.L["Check the current plan and realm date."]) end
        end))
        row("Discard proposal",act(function() A.proposal=nil end))
    end
    local m=s.meeting
    if m then
        show(row,m)
        if not m.closed then
            row("Cancel my reminder only",act(function() m.closed=true;A:Save(s) end))
        end
    end
    row("Plan or reschedule   /   Date, start, end, organizer, role, title",input("meet"))
    row("/ag plans meet YYYY-MM-DD 19:00 21:00 Ash healer Blackrock Depths",input("meet"))
    row("/ag plans guildmeet   /   Match the current guild date, start and title",input("guildmeet"))
    row("Review guild plan and roster",go("tripGuild"))
    row("Repeating preparation   /   Personal checks never grant game credit")
    if s.week then cycleRows("week",s.week,row,act)
    else row("/ag plans weekly TASK   /   Needs the game reset time",input("weekly")) end
    if s.raid then cycleRows("raid",s.raid,row,act) end
    row("Refresh raid saves and choose a raid",go("raidVisits"))
end
