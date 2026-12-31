-- Journey presents the plan. Specialist pages remain the owners of their data.
local E=AetherGuide
local T,P=E.ConnectedTrip,E.JourneyGoals
local function menu(rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    local function go(page) return function() open(page) end end
    local function review(x)
        return function() if P:Preview(x) then open("planReview") end end
    end
    return row,go,review
end
function P.Core()
    return {kind="quest",id=7848,name="Attunement to the Core"}
end
local function checkpoint(row)
    local s,i,g=E:GetActiveStep()
    if g and s then
        row("Chapter retained   /   "..g.title.."   /   Step "..i)
        if s.questId and s.questId>0 then row("Quest #"..s.questId.."   /   "..s.action.."   /   "..P:Quest(s.questId)) end
    else row("Journey keeps your current guide selection.") end
    local t=AetherGuideCharDB.connectedTrip
    if t then row(t.pin and "Personal pin and paused trip retained." or "Active trip and chapter return retained.") end
end
function P:Headline(row,open,busy)
    if self.Level()<60 or not T:Available() then return end
    local a,x=self:Book()
    local function show() open("plans") end
    if not a then row("Review saved goals",show);return end
    if x and not busy then
        local action=self:Evidence(x)
        row("Primary   /   "..x.name.."   /   "..action,show)
        return true
    elseif not a.seen and not busy then
        row("Level 60   /   Continue chapter or explore goals",show)
        row("Decide later",function() self:Later();open("journey") end)
    else row("Long-term plans",show) end
end
local function goal(x)
    local info,met=P:Evidence(x)
    local name=x.state=="done" and "Finished" or x.state=="primary" and "Primary" or x.state=="paused" and "Paused" or "Saved"
    return name.."   /   "..x.name.."   /   "..(met and x.state~="done" and "Review completion" or info)
end
E.ActivityPages.plans=function(_,rows,open)
    local row,go,review=menu(rows,open)
    row("Journey",go("journey"))
    if not T:Available() then row("Review your goals outside combat.");return end
    local a,main=P:Book()
    if not a then row("Goal data needs review. Existing goals unchanged.");return end
    local c=AetherGuideCharDB
    local function later() P:Later();open("journey") end
    checkpoint(row)
    if P.Level()<60 then row("Preview or save goals now. Choose a primary goal at 60.")
    elseif not a.seen then
        row("Continue chapter",later)
        row("Decide later   /   Keep the current objective",later)
    end
    if c.connectedTrip then row("Return to the interrupted trip",go("trip"))
    elseif a.returnKey and E:IsPaused() then
        if a.returnKey==T:Anchor() then
            row("Resume chapter at saved step",function() if P:Resume() then open("journey") end end)
        else row("Return point changed. Review the route in Journey.",go("journey")) end
    elseif main and not E:IsPaused() and T:Anchor() then
        local key=T:Anchor()
        row("Pause this chapter for my primary goal",function()
            if key==T:Anchor() and select(2,P:Book())==main and P:PauseChapter() then open("plans") end
        end)
    end
    if main then row(goal(main),review(main)) end
    row("This week   /   Session time, supplies and commitments",go("planWeek"))
    row("Raid visits, encounters and loot wishes",go("raidVisits"))
    if P.agenda then P.agenda:Links(row,go) end
    row("Fresh 60   /   Preview the first two weeks",go("planIntro"))
    for _,x in ipairs(a.list) do if x~=main then row(goal(x),review(x)) end end
    row("Choose a goal   /   "..#a.list.." of 24 saved")
    row("Attunement to the Core   /   Quest #7848",review(P.Core()))
    local s=E:GetActiveStep()
    if s and s.questId and s.questId>0 and s.questId~=7848 then
        row("Finish current quest #"..s.questId,review({kind="quest",id=s.questId,name="Chapter quest #"..s.questId}))
    end
    row("Reach 100 spendable gold",review({kind="free",target=1000000,name="100g after reserves"}))
    row("Finish a battleground practice session",review({kind="practice",name="Battleground practice"}))
    local st=c.tripStanding
    if type(st)=="table" and type(st.fid)=="number" and type(st.goal)=="number" then
        local name="Faction #"..st.fid.."   /   Standing "..st.goal
        row("Track "..name,review({kind="standing",id=st.fid,target=st.goal,name=name}))
    else row("Choose a reputation target",go("tripStanding")) end
    row("/ag plans personal TEXT   /   Your own stopping point")
    row("/ag plans free 50   /   Spendable gold       /ag plans money 50   /   Total gold")
    row("/ag plans skill 300 Mining       /ag plans item 13446 5       /ag plans quest 7848")
end
E.ActivityPages.planReview=function(_,rows,open)
    local row,go=menu(rows,open)
    local p=P.preview
    local a,main=P:Current(p)
    row("All goals and chapter return",go("plans"))
    if not a then row("The plan or chapter changed. Choose a goal again.");return end
    local x=p.x
    local function act(mode)
        return function()
            if P:Change(p,mode) then open("plans") else open("planReview") end
        end
    end
    row(x.name)
    if x.kind=="intro" and x.side==P.Side() then
        local g=P:Introduction()
        if g and g.steps[x.id] then row(g.steps[x.id].note) end
    end
    local text,met,manual=P:Evidence(x)
    row(text)
    if x.state=="done" then row("Goal complete   /   Choose another goal or resume the chapter.",go("plans"))
    else
        checkpoint(row)
        if main and main~=x then row("Changing primary will save   /   "..main.name) end
        row("Planning keeps the route and profile. Pause the chapter separately when ready.")
        if P.agenda then P.agenda:Goal(x,row,go,open) end
        if x.kind=="quest" and x.id==7848 then
            local held=E.CampaignAudit:Evidence(7848)=="held"
            if held then row("Group route   /   Check the Blackrock Depths entrance, risks, travel and return time.") end
            row("Only the hand-in counts. Check raid access and reputation separately.")
            if p.i and (held or x.potions) then
                local want=not x.potions
                row(want and "Add optional target of 5 Major Healing Potions" or "Drop the optional potion target",function()
                    if P:Supplies(p,want) then open("planWeek") end
                end)
            end
            row("Review raid visits",go("raidVisits"))
            row("Studio   /   Create a private Core route",function()
                if P:Current(p) and E.StudioDesk:CoreDraft() then open("desk") end
            end)
        elseif x.kind=="item" then row("Requires the stated quantity in your bags. Check eligibility, source and travel.",go("tripAtlas"))
        elseif x.kind=="money" or x.kind=="free" then row("Check savings and expenses",go("tripFunds"))
        elseif x.kind=="standing" then row("Check reputation sources",go("tripStanding"))
        elseif x.kind=="skill" then row("Check materials and recipes",go("tripCraft")) end
        row("No fare or duration assumed. Check costs and group requirements before leaving.")
        if P.Level()>=60 and x~=main then row("Make primary",act("primary")) end
        if x.state~="saved" then row("Save for later",act("saved")) end
        if p.i and x.state~="paused" then row("Pause goal",act("paused")) end
        if p.i and (met or manual) then row(manual and "Mark personal milestone complete" or "Confirm observed result",act("done")) end
    end
    if p.i and main~=x then
        if p.retire then row("Confirm removal from plans and history",act("retire"))
        else row("Review removal",function() if P:Current(p) then p.retire=true;open("planReview") end end) end
    end
end
E.ActivityPages.planIntro=function(_,rows,open)
    local row,go,review=menu(rows,open)
    row("Long-term plans",go("plans"))
    local g=P:Introduction()
    if not g then row("Check your faction and Endgame pack.");return end
    row("Suggested pace only. Select a personal milestone to save it.")
    for i,s in ipairs(g.steps) do
        local x={kind="intro",id=i,side=g.faction,name="Fresh 60   /   Step "..i}
        row(s.note,review(x))
    end
end
-- Estimated minutes include travel in both directions and time to regroup.
-- A missing estimate cannot silently make a trip fit.
function P.Fits(limit,out,work,wait,back)
    local function good(n) return type(n)=="number" and n>=0 and n<=1440 and n%1==0 end
    if not (good(limit) and good(out) and good(work) and good(wait) and good(back)) or work==0 then return nil end
    local total=out+work+wait+back
    return total<=limit,total
end
function P:Window(minutes,out,work,wait,back)
    local a,main=self:Book()
    if not T:Available() or not main then return false end
    local _,total=self.Fits(minutes,out,work,wait,back)
    if not total then return false end
    self.window={owner=AetherGuideCharDB,x=main,rev=a.rev,minutes=minutes,total=total,
        out=out,work=work,wait=wait,back=back}
    return true
end
E.ActivityPages.planWeek=function(_,rows,open)
    local row,go,review=menu(rows,open)
    row("Long-term plans",go("plans"))
    local a,x=P:Book()
    if not a or not T:Available() then return end
    if x then
        row(goal(x),review(x))
        local w=P.window
        if w and w.x==x and w.rev==a.rev and w.owner==AetherGuideCharDB then
            row(("Your estimate   /   Out %d   /   Task %d   /   Wait %d   /   Back %d min"):format(w.out,w.work,w.wait,w.back))
            row(w.total.." of "..w.minutes.." min   /   "..(w.total+5>w.minutes and "Leave travel for later. Review preparation here." or "Fits your estimate. Verify conditions before travel."))
            if P.agenda then
                local fits,left=P.agenda.Fit(w.minutes,w.out,w.work,w.wait,w.back,5)
                row("With 5 min to regroup   /   "..(fits and left.." min spare" or (-left).." min short. Review a town task instead."))
            end
            for _,n in ipairs({15,30,60,90}) do
                local m=n
                row("Set available time to "..m.." min",function()
                    if P.window==w and select(2,P:Book())==x and P:Window(m,w.out,w.work,w.wait,w.back) then open("planWeek") end
                end)
            end
        end
        row("Estimate minutes   /   /ag plans time AVAILABLE OUT TASK WAIT BACK")
    end
    if P.agenda then P.agenda:Summary(row,go) end
    local b=T:Budget(0,0)
    if b then row("Spendable "..E.Workshop.Money(b.free).."   /   Protected "..E.Workshop.Money(b.goal),go("tripFunds")) end
    local plan=T.social:Current()
    if plan and not plan.closed then row("Guild plan   /   "..plan.title.."   /   "..plan.when.."   /   Verify attendance",go("tripGuild")) end
    local v=P.raids:Current()
    if v then row("Review visit   /   "..v.key.."   /   "..v.role,go("raidVisits")) end
    local core
    for _,g in ipairs(a.list) do
        if g.state=="saved" then row(goal(g),review(g)) end
        if g.kind=="quest" and g.id==7848 and (g.state=="saved" or g.state=="primary") then core=g end
    end
    if core and core.potions and E.CampaignAudit:Evidence(7848)=="held" then
        local n=T.standing.Available(13446)
        local data=P.agenda and P.agenda:State()
        if data and data.needs then
            local needs,allocated=P.agenda:Needs(data)
            n=allocated[#needs]
        end
        if n and n<5 then
            row("Optional   /   "..n.." of 5 unreserved Major Healing Potions   /   "..(5-n).." short")
            row("Review crafting queue",go("tripCraft"))
            row("Compare market listings",go("tripMarket"))
        elseif n==nil then row("Check bags and supply reservations.") end
    end
    row("Review raids and saved instances",go("raidVisits"))
    row("Open the weekly reset list in chat",function()
        if T:Available() then E.slashCommands.endgame.fn("week") end
    end)
end
E:RegisterSlash("plans",function(rest)
    if not T:Available() then return end
    local cmd,arg=tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local page=({[""]="plans",week="planWeek",raids="raidVisits",intro="planIntro"})[cmd]
    if P.agenda and P.agenda.commands[cmd] then page=P.agenda.commands[cmd](arg);cmd="" end
    local n,tail=arg:match("^(%d+)%s*(.*)$")
    n=tonumber(n)
    local x
    if cmd=="time" then
        local a,b,c,d,e=arg:match("^(%d+) +(%d+) +(%d+) +(%d+) +(%d+)$")
        if a and P:Window(tonumber(a),tonumber(b),tonumber(c),tonumber(d),tonumber(e)) then page="planWeek" end
    elseif cmd=="personal" then x={kind=cmd,name=arg}
    elseif cmd=="skill" and n then x={kind=cmd,name=tail.."   /   "..n,skill=tail,target=n}
    elseif cmd=="item" and n then x={kind=cmd,id=n,name="Item #"..n,target=tail=="" and 1 or tonumber(tail)}
    elseif n and tail=="" then
        if cmd=="quest" then x={kind=cmd,id=n,name="Finish quest #"..n}
        elseif cmd=="free" or cmd=="money" then
            x={kind=cmd,target=n*10000,name=n.."g "..(cmd=="free" and "after reserves" or "on hand")}
        end
    end
    if x and P:Preview(x) then page="planReview" end
    if not page then E:Print(E.L["Check your plan and values with /ag plans."]);return end
    E.CampaignJourney:Open(page)
end,"open Journey goals, weekly preparation and raid visits")
