-- Evidence follows the character. Denominators follow the installed catalogue.
local E=AetherGuide
local T=E.ConnectedTrip
local X,A,B=T.expedition,T.atlas,T.town
local function book()
    local c=AetherGuideCharDB
    if c.tripAtlas==nil then c.tripAtlas={} end
    if type(c.tripAtlas)=="table" then return c.tripAtlas end
end
function X:Count()
    if not T:Available() then return end
    local a,co=book(),E.Collections
    if not a or (a.review and type(a.review)~="table") then return end
    local old=a.review or {}
    local r={eligible=0,known=0,unknown=0,excluded=0,missing=0,rows={},loaded=co:Ensure()}
    local seen,save,n={},{},0
    local function remember(k,v)
        if n<128 then save[k]=v or true;n=n+1 end
    end
    for _,e in ipairs(r.loaded and co:Data().entries or {}) do
        local k=e.key
        if B.Text(k,96) and not seen[k] then
            seen[k]=true
            local status="Ineligible"
            local proof=B.Text(old[k],40) and old[k] or nil
            local fits=co.Fits(e)
            if fits then
                r.eligible=r.eligible+1
                local v=A:Resolve(k)
                local how=v and v.seen
                if how and how~="confirmed" then proof=how end
                if how or proof then
                    r.known=r.known+1
                    status=how or "Earlier evidence   /   "..proof
                else r.unknown=r.unknown+1;status="Ownership unknown" end
            else r.excluded=r.excluded+1 end
            remember(k,proof)
            r.rows[#r.rows+1]={text=status.."   /   "..co.Name(e),key=fits and k}
        end
    end
    for k,how in pairs(old) do
        if not seen[k] and B.Text(k,96) and n<128 then
            r.missing=r.missing+1
            local proof=B.Text(how,40) and how or nil
            remember(k,proof)
            r.rows[#r.rows+1]={text="Unavailable   /   "..k..(proof and "   /   Prior "..proof or "")}
        end
    end
    table.sort(r.rows,function(x,y) return x.text<y.text end)
    a.review=save
    return r
end
B.Page("expJournal",function(_,row)
    row("Wishes and visits",function() return "tripAtlas" end)
    local r=X:Count()
    if not r then row("Check saved collection data.");return end
    if r.loaded and r.eligible>0 then
        row(("Mounts and pets   /   %d of %d eligible with evidence   /   %d unknown"):format(r.known,r.eligible,r.unknown))
    else row("No eligible catalogue available. Completion unknown.") end
    row(r.excluded.." ineligible   /   "..r.missing.." unavailable since review")
    for _,v in ipairs(r.rows) do
        local key=v.key
        row(v.text,key and function() return A:Preview(key) and "tripVisit" end)
    end
end)

local function visible() return E:GetSetting("mapSecrets")~=false end
function X:Safe(text,step)
    if visible() or not text then return text end
    if step and (step.secret or step.spoiler or step.kind=="story") then return "Optional discovery hidden." end
    local lower=text:lower()
    local function match(s) return s and #s>3 and lower:find(s:lower(),1,true) end
    for _,list in pairs(E.MapSecrets.spots) do
        for _,s in ipairs(list) do
            if match(s.name) or match(s.note) then return "Optional discovery hidden." end
        end
    end
    for _,p in ipairs(E.StoryPlaces.cache and E.StoryPlaces.cache.list or {}) do
        if match(p.story) then return "Story hidden." end
    end
    return text
end
B.commands.watch=function(_,s)
    local a,id=book(),tonumber(s)
    if not a or not B.Int(id,9999999) then return false end
    a.rare=id>0 and id or nil
    return true,"expWatch"
end
local function clues(row,m)
    if not m then return end
    E.MapSecrets:EnsureData()
    for i,s in ipairs(E.MapSecrets.spots[m] or {}) do
        local key=m.."/"..i
        local stage=X.clue==key and X.detail or 0
        local line="Optional discovery "..i.."   /   Show hint"
        if stage==1 then
            local hint=s.name=="The eye of the skull" and "Examine the shape of the cave entrance." or "No safe hint available."
            line=hint.."   /   Reveal this place"
        elseif stage==2 then line=("%s  %.1f, %.1f   /   Conceal"):format(s.name,s.x,s.y) end
        row(line,function()
            if not visible() and m==E.MapSecrets:CurrentZone() and stage==(X.clue==key and X.detail or 0) then
                X.clue,X.detail=key,(stage+1)%3
            end
        end)
    end
end
B.Page("expWatch",function(_,row)
    local a=book()
    if not a then return end
    row("Appearance wishes   /   "..#(AetherGuideCharDB.wardrobeGoals or {}),function() return "tripLooks" end)
    row("Mounts and pets",function() return "expJournal" end)
    row("Watch a rare by NPC ID   /   Enter 0 to clear",B.Input("watch"))
    if B.Int(a.rare) then
        local r=E.RareWatch:Log()[a.rare]
        local state=r and not r.by and (r.lastKill and "Personal kill" or r.seen and "Personal sighting")
        row("Rare #"..a.rare.."   /   "..(state or "No personal evidence"))
    end
    row("Discovery and spoiler settings",function() return "tripWorld" end)
    E:LoadAdaptivePack("AetherGuide_Explorer")
    if not visible() then
        row(a.story and "Tracked story hidden" or "Story places hidden")
        clues(row,E.MapSecrets:CurrentZone())
        return
    end
    local sp=E.StoryPlaces
    local list=sp:All()
    if #list==0 then row("Story data unavailable. Review loaded guides.") end
    local function line(p)
        local active=a.story==p.key
        local found=sp.Found(p,sp.Visits(false),function(q) return E:IsQuestDone(q) end)
        row((active and "Tracked   /   " or "Track   /   ")..p.story.."   /   "..p.name..(found and "   /   Found" or ""),function()
            if visible() and active==(a.story==p.key) then a.story=not active and p.key or nil end
        end)
    end
    for _,p in ipairs(list) do if a.story==p.key then line(p) end end
    row("Story places   /   Select one to follow")
    for _,p in ipairs(list) do if a.story~=p.key then line(p) end end
end)

-- Only a dated calendar occurrence can supply a finish. Never project from
-- last year's event or assume that a guide means the event is running.
B.commands.window=function(_,s)
    local work,back=s:match("^(%d+)%s+(%d+)$")
    work,back=tonumber(work),tonumber(back)
    if not B.Int(work,1440) or not B.Int(back,1440) or back==0 then return false end
    X.window={work=work,back=back,c=AetherGuideCharDB}
    return true,"expStanding"
end
function X:Events()
    local ec=E.EventCountdown
    local ready,now=pcall(ec.CalendarNow)
    if not ready or type(now)~="number" or now<=0 then return {} end
    local ok,list=pcall(ec.Read)
    local valid={}
    for _,v in ipairs(ok and type(list)=="table" and list or {}) do
        if type(v)=="table" and B.Text(v.title,100) and type(v.start)=="number" and type(v.finish)=="number"
            and v.start>0 and v.finish>v.start and v.finish<9999999999 then valid[#valid+1]=v end
    end
    return ec.Upcoming(valid,now)
end
B.Page("expStanding",function(_,row)
    local r,h=T.standing,E.RepHistory
    local c=AetherGuideCharDB
    row("Compare or save a standing target",function() return "tripStanding" end)
    local p=r.preview and r.preview.owner==c and r.preview or c.tripStanding
    local plan=r:Plan(p)
    if plan then
        row(plan.name.."   /   Effects per turn-in")
        local key=h.Key()
        local totals=key and h.Totals(AetherGuideDB.repHistory,plan.name,key)
        if totals and totals.n>0 then
            row(("Personal history   /   +%d   /   %d losses   /   %d changes"):format(totals.quest+totals["repeat"]+totals.other,totals.losses,totals.n))
        else row("No personal history available   /   /ag reps history on") end
        for _,v in ipairs(plan.sources) do
            row(v.h.label.."   /   #"..v.h.q.."   /   "..(v.block or "Check faction trade-offs"))
            local effects=E.RepFacts.Effects(v.h.q)
            if #effects==0 then row("Other effects unknown") end
            for _,e in ipairs(effects) do
                row((e.amount and e.amount<0 and "Loss   /   " or "")..e.name.."   /   "..(e.amount and ("%+d"):format(e.amount) or "Verify"))
            end
        end
        if #plan.sources==0 then row("No projected turn-ins at this standing.") end
    end
    row("Set activity and return minutes",B.Input("window"))
    local w=X.window
    if w and w.c~=c then w=nil end
    if w then row(w.work.." min activity   /   "..w.back.." min return") end
    row("Refresh the calendar and travel margin",function() E.EventCountdown.ForgetCache() end)
    local list=X:Events()
    if #list==0 then row("No verified calendar window. Check the realm calendar.");return end
    for _,e in ipairs(list) do
        local mark=date and date("%Y-%m-%d %H:%M",e.on and e.finish or e.start) or E.EventCountdown.Duration(e.secs)
        row(e.title..(e.on and "   /   Ends " or "   /   Opens ")..mark.."   /   Realm calendar")
        if e.on then
            local left=math.floor(e.secs/60)
            row(left.." min left   /   "..(not w and "Check travel time" or left<=w.back and "Return now"
                or left<=w.work+w.back and "Too little time for both" or (left-w.work-w.back).." min spare after return"))
        end
    end
end)
