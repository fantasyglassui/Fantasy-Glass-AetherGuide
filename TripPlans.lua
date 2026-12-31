-- Optional follow-ups to an outfit or an agreed guild plan. Viewing these
-- rows does not assign a seat, send a reminder or change a route.
local E=AetherGuide
local T=E.ConnectedTrip
local W=E.Wardrobe
local U={}
T.plans=U
local function have()
    return {count=function(id) return E.CampaignReadiness.Carried(id) or 0 end,
        journal=function() return false end,luck=function() return false end,done=function() return false end,confirmed={}}
end
E.ActivityPages.tripLooks=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Back to Collections",function() open("tripAtlas") end)
    if not T:Available() or not E.Collections:Ensure() then row("Outfit catalogue unavailable.");return end
    row("Current bags   /   Check eligibility and source before traveling.")
    local list=W:List(have())
    if #list==0 then row("No matching sets in the loaded pack.");return end
    local function show(key) return function() U.set=key;open("tripLooks") end end
    local function toggle(set,expected)
        return function()
            if not T:Available() or U.set~=set.key or W:IsGoal(set.key)~=expected then return end
            local ok=E.Collections.Toggle(AetherGuideCharDB.wardrobeGoals,set.key,W.MAX_GOALS)
            if ok==nil then E:Print(E.L["The outfit wish list is full."]) end
            open("tripLooks")
        end
    end
    for _,r in ipairs(list) do
        if U.set==r.set.key then
            local goal=W:IsGoal(r.set.key)
            row(W.SetLine(r,1))
            row(goal and "Remove outfit wish" or "Save outfit wish",toggle(r.set,goal))
            for _,piece in ipairs(W.SetRows(r.set,have())) do
                row(W.PieceLine(piece))
            end
        end
    end
    for _,r in ipairs(list) do
        row((W:IsGoal(r.set.key) and "Wanted   /   " or "")..r.set.name.."   /   "..r.have.." of "..r.total,show(r.set.key))
    end
end
function U.Summary(p)
    local n,used=T.social.Count(p)
    local pending,reserve,again=0,0,0
    for _,a in pairs(p.people) do
        if a.state=="pending" then pending=pending+1
        elseif a.state=="reserve" then reserve=reserve+1
        elseif a.state=="reconfirm" then again=again+1 end
    end
    local slots=("Open roles   /   Tank %d   /   Healer %d   /   Damage %d"):format(1-used.tank,1-used.healer,3-used.damage)
    local note=("%s   /   %s   /   Revision %d   /   %d of 5 confirmed. %s"):format(p.title,p.when,p.rev,n,slots)
    return note,pending,reserve,again
end
function U:Brief(p,rev)
    if not T:Available() or not p or p~=T.social:Current() or p.closed or p.rev~=rev then return false end
    self.preview={p=p,rev=rev}
    return true
end
E.ActivityPages.tripBrief=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Private guild planner",function() open("tripGuild") end)
    local b=U.preview
    local function valid() return b and b==U.preview and b.p==T.social:Current() and b.p.rev==b.rev and not b.p.closed end
    if not valid() then row("Time, roster or plan changed. Reopen the briefing.");return end
    local note,pending,reserve,again=U.Summary(b.p)
    row(note)
    row(("Pending %d   /   Reserve %d   /   Reconfirm %d"):format(pending,reserve,again))
    row("Copy only the event, time, revision and openings. Check your audience before pasting.")
    row("Show text for manual sharing",function()
        if valid() and E.OpenCopyText then E.OpenCopyText("Event summary",note) end
    end)
    row("Check personal entry, roles and rewards   /   No costs entered",function()
        if not valid() then return end
        if T:Compare(b.p.title,0,0) then open("tripRun")
        else E:Print(E.L["No matching dungeon. Review the name and compare a run manually."]) end
    end)
end
