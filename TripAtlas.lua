-- Character wishes use the established catalogue keys. A visit is never proof
-- of ownership. Do not put raw secret names or coordinates in the checkpoint.
local E=AetherGuide
local T=E.ConnectedTrip
local A={radius=600}
T.atlas=A
local function map()
    local v=C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
    if type(v)=="number" and v>0 then return v end
end
local function store()
    local c=AetherGuideCharDB
    if type(c.tripAtlas)~="table" then c.tripAtlas={} end
    return c.tripAtlas
end
local function allowed()
    return E:GetSetting("mapSecrets")~=false
end
local function entry(key)
    local co=E.Collections
    local e=type(key)=="string" and co:Loaded() and co:Data().byKey[key]
    if e and co.Fits(e) then return e end
end
local function count(id) return E.CampaignReadiness.Carried(id) end
local function evidence(e)
    local how=E.Collections.HasHow(e,{count=function(id) return count(id) or 0 end})
    if how then return how end
    local seen=store().seen
    if type(seen)=="table" and e.itemId and seen[e.itemId] then return "previously carried" end
end
function A:Observe()
    if not T:Available() then return end
    local a=AetherGuideCharDB.tripAtlas
    if type(a)~="table" or not a.pin then return end
    local e=entry(a.pin)
    if not e or not e.itemId or (count(e.itemId) or 0)<1 then return end
    if type(a.seen)~="table" then a.seen={} end
    if a.seen[e.itemId] then return end
    local n,old,at=0
    for k,v in pairs(a.seen) do
        n=n+1
        if type(v)=="number" and (not at or v<at) then old,at=k,v end
    end
    if n>=64 then if old then a.seen[old]=nil else return end end
    a.seen[e.itemId]=E.Now()
    E:FireEvent("TRIP_ATLAS_CHANGED")
end
function A:Pin(e)
    if not T:Available() or not e or entry(e.key)~=e then return false end
    local c=AetherGuideCharDB
    local a=store()
    if a.pin==e.key then a.pin=nil;return true end
    if not E.Collections:IsGoal(e.key) and not E.Collections.Toggle(c.collectGoals,e.key) then return false end
    a.pin=e.key
    a.zone=e.step and e.step.zoneMapId
    self.dismiss=nil
    self:Observe()
    return true
end
local function secretKey(m,s) return ("secret:%d:%.1f:%.1f"):format(m,s.x,s.y) end
function A:Places(m)
    local out,seen={},{}
    if not m or not allowed() then return out end
    for _,v in ipairs(E.Discovery:Log()) do if type(v)=="table" and v.key then seen[v.key]=true end end
    local past=E.Discovery:Seen() or {}
    local added={}
    for _,s in ipairs(E.MapSecrets:For(m)) do
        local key=secretKey(m,s)
        if not added[key] then
            local got=seen[key] or past[E.Discovery.KeyOf(key)]
            out[#out+1]={key=key,name=s.name,detail=s.note,map=m,x=s.x/100,y=s.y/100,seen=got}
            added[key]=true
        end
    end
    return out
end
function A:Resolve(key)
    if type(key)~="string" or not T:Available() then return end
    if T.town and key:match("^town:") then return T.town:Current(key) end
    local m=tonumber(key:match("^secret:(%d+):"))
    if m then
        if allowed() and map()==m then
            for _,v in ipairs(self:Places(m)) do if key==v.key then return v end end
        end
        return
    end
    local e=entry(key)
    if not e then return end
    local v={key=key,e=e,name=E.Collections.Name(e),detail=e.detail,seen=evidence(e)}
    if e.step then v.map,v.x,v.y=E:GetStepPoint(e.step) end
    return v
end
local function distance(v)
    if v and v.map==map() and v.x and v.y then
        return E.Discovery.Yards(E.Travel.ToWorld(v.map,v.x,v.y),E.Discovery.Me())
    end
end
function A:Preview(key)
    local v=self:Resolve(key)
    if not v then return false end
    v.anchor,v.guide,v.index=T:Anchor()
    self.others=nil
    v.owner=AetherGuideCharDB
    v.distance=distance(v)
    self.preview=v
    return true
end
function A:Nearby()
    local a=AetherGuideCharDB.tripAtlas
    if type(a)~="table" or not a.pin or self.dismiss==a.pin or not E.Collections:IsGoal(a.pin) then return end
    local v=self:Resolve(a.pin)
    if not v or v.seen or not v.e or v.e.how~="vendor" or not count(v.e.itemId) then return end
    local d=distance(v)
    if d and d<=self.radius then return v,math.floor(d+0.5) end
end
local function free()
    return not AetherGuideCharDB.connectedTrip and not E:IsPaused() and E.MyPins and not E.MyPins.target
        and not T.partner.plan and not E:IsHardcoreProfile()
end
function A:Navigate(t)
    if T:RunHeld() then return false end
    if not T:Owns(t) or not t.outing or E.MyPins.target or E:IsHardcoreProfile() then return false end
    local v=self:Resolve(t.outing)
    if not v or v.seen or not distance(v) then return false end
    if not E.MyPins:PointAt(v.map,v.x,v.y,v.name) then return false end
    T.target=E.MyPins.target
    return true
end
function A:Start(p)
    if not p or self.preview~=p or not T:Available() or not free() or not p.anchor
        or p.owner~=AetherGuideCharDB or p.anchor~=T:Anchor() then return false end
    local v=self:Resolve(p.key)
    if not v or v.seen or v.map~=p.map or p.x~=v.x or p.y~=v.y or not distance(v) then return false end
    local t={v=1,project="visit",anchor=p.anchor,outing=p.key}
    AetherGuideCharDB.connectedTrip=t
    E:SetPaused(true)
    if self:Navigate(t) then return true end
    if AetherGuideCharDB.connectedTrip==t then AetherGuideCharDB.connectedTrip=nil;E:SetPaused(false) end
    return false
end
function A:ResumeRows(row,open,t)
    if not T:Owns(t) then
        row("The chapter changed. Review the saved step before resuming.")
        row("Remove stale visit",function() T:Forget(t);open("journey") end)
        return
    end
    if t.town and T.town then
        row("Review town stops and return",function() open("tripTown") end)
    end
    local v=self:Resolve(t.outing)
    row(v and ("Current visit   /   "..v.name) or "Visit paused. Check zone, catalogue and discovery settings.")
    if v and v.seen then row("Evidence   /   "..tostring(v.seen==true and "journal" or v.seen)) end
    if v and not v.seen and not E.MyPins.target then
        row("Review and restore marker",function() self:Navigate(t);open("trip") end)
    end
    row("Resume leveling",function() if T:Finish(t,true) then open("journey") end end)
end
local function view(rows,open)
    local function row(s,fn) rows[#rows+1]={text=s,onClick=fn} end
    local function pick(key)
        return function() if A:Preview(key) then open("tripVisit") else open("tripAtlas") end end
    end
    return row,pick
end
E.ActivityPages.tripAtlas=function(_,rows,open)
    local row,pick=view(rows,open)
    row("Journey plans",function() open("trip") end)
    if not T:Available() then return end
    if T.expedition then
        row("Collection progress and unavailable goals",function() open("expJournal") end)
        row("Tracked discoveries",function() open("expWatch") end)
    end
    row("Outfits and missing pieces",function() open("tripLooks") end)
    row("Discover this zone",function() open("tripWorld") end)
    row("Reputation targets",function() open("tripStanding") end)
    local co=E.Collections
    if not co:Ensure() then row("Catalogue unavailable. Saved interests retained.");return end
    A:Observe()
    local a=store()
    row("My wishes   /   Select to preview a visit")
    for _,key in ipairs(AetherGuideCharDB.collectGoals or {}) do
        local v=A:Resolve(key)
        if v then row((key==a.pin and "Pinned   /   " or "")..v.name.."   /   "..(v.seen or "wanted"),pick(key))
        else row("Saved interest   /   Check pack or eligibility") end
    end
    row("Find a goal   /   /ag journey trip find NAME")
    local function filter(kind) return function() A.kind=kind;A.query=nil;A.page=1;open("tripAtlas") end end
    row("View this zone",filter(nil))
    row("All companions",filter("pet"))
    row("All mounts",filter("mount"))
    local m=map()
    local list={}
    for _,e in ipairs(co:Data().entries) do
        if co.Fits(e) then
            local match=A.query and ((e.name or "").." "..co.Name(e).." "..e.key):lower():find(A.query,1,true)
            if match or (not A.query and (A.kind and e.kind==A.kind or not A.kind and m and e.step and e.step.zoneMapId==m)) then
                list[#list+1]=e
            end
        end
    end
    table.sort(list,function(x,y) return x.key<y.key end)
    local page=math.max(1,math.min(A.page or 1,math.ceil(#list/12)))
    row((allowed() and A.query or A.kind or "Current zone").."   /   "..#list.." matching entries")
    for i=(page-1)*12+1,math.min(#list,page*12) do
        local e=list[i]
        row(co.Name(e).."   /   "..(evidence(e) or e.how),pick(e.key))
    end
    if page>1 then row("Previous results",function() A.page=page-1;open("tripAtlas") end) end
    if page*12<#list then row("More results",function() A.page=page+1;open("tripAtlas") end) end
end

E.ActivityPages.tripVisit=function(_,rows,open)
    local row,pick=view(rows,open)
    row("Collections",function() open("tripAtlas") end)
    local p=A.preview
    local v=p and p.owner==AetherGuideCharDB and A:Resolve(p.key)
    if not v then row("Visit unavailable. Review the zone or settings.");return end
    local e=v.e
    row(v.name.."   /   "..(v.seen and (e and v.seen or "in journal") or "no evidence here"))
    if v.detail then row(v.detail) end
    if v.map and v.x and v.y then row(("Map %d   /   %.1f, %.1f"):format(v.map,v.x*100,v.y*100)) end
    if e then
        local a=store()
        local co=E.Collections
        local goal=co:IsGoal(e.key)
        row(goal and "Remove wish" or "Save wish",function()
            if T:Available() and A.preview==p and co:IsGoal(e.key)==goal then
                if co.Toggle(AetherGuideCharDB.collectGoals,e.key)==nil then E:Print(E.L["The wish list is full."]) end
                if a.pin==e.key then a.pin=nil end
            end
            open("tripVisit")
        end)
        row(a.pin==e.key and "Unpin this goal" or "Pin this goal",function()
            if p==A.preview and not A:Pin(e) then E:Print(E.L["Check the wish list limit."]) end
            open("tripVisit")
        end)
        if e.rep and e.rep.factionId then
            row("Review required standing",function()
                if T.standing:Preview(e.rep.factionId,e.rep.standing or 8) then open("tripStanding") end
            end)
        end
        if e.how=="vendor" then
            local b=T:Budget(0,0)
            row("Verify price and stock at the vendor   /   "..(b and E.Workshop.Money(b.free).." spendable" or "cash unknown"))
            local total,found,others=0,0,{}
            for _,x in ipairs(co:Data().entries) do
                if x.how=="vendor" and co.Fits(x) and x.step then
                    local m,i,j=E:GetStepPoint(x.step)
                    if m and m==v.map and i==v.x and j==v.y then
                        total=total+1
                        if evidence(x) then found=found+1 elseif e.key~=x.key then others[#others+1]=x end
                    end
                end
            end
            row(("Evidence at this stop   /   %d of %d   /   Show other wishes"):format(found,total),
                function() A.others=not A.others;open("tripVisit") end)
            if A.others then for _,x in ipairs(others) do row(co.Name(x),pick(x.key)) end end
        end
    end
    if p.guide then row("Return   /   "..p.guide.title.."   /   Step "..p.index) end
    local d=distance(v)
    if d then row(math.floor(d+0.5).." yd straight line. Verify the walking route.") end
    if v.seen then row("No automatic follow-up.")
    elseif p.anchor and d and free() then
        row("Start optional visit",function() if A:Start(p) then open("trip") else open("tripAtlas") end end)
    else row("Preview only. Check current zone, profile and active trips.") end
    if e and store().pin==e.key then row("Dismiss until zone change",function() A.dismiss=e.key;open("journey") end) end
end
E.ActivityPages.tripWorld=function(_,rows,open)
    local row,pick=view(rows,open)
    row("Collections",function() open("tripAtlas") end)
    if not T:Available() then return end
    row(allowed() and "Hide secrets and story spoilers" or "Reveal secrets and story spoilers",function()
        if not T:Available() then return end
        local reveal=not allowed()
        E:SetSetting("mapSecrets",reveal)
        E:SetSetting("storySpoilers",reveal)
        A.preview=nil
        open("tripWorld")
    end)
    local m=map()
    if not m then row("Zone unavailable.");return end
    local journal=E.Discovery:Log()
    local counts=E.Discovery.Counts(journal,m)
    row("My local entries   /   "..counts.area.." areas   /   "..counts.rare.." rare sightings   /   "..counts.treasure.." treasures")
    if E.CampaignZones and E:GetActiveGuide() then
        row("Review zone quests and missing links",function()
            if T:Available() and m==map() then E.CampaignZones:Open(m) end
        end)
    end
    if not allowed() then row("Hidden places and clues are concealed.");return end
    local shown=0
    for i=#journal,1,-1 do
        local j=journal[i]
        if j.map==m and j.name then
            row((j.kind or "Entry").."   /   "..j.name..(j.kind=="rare" and (j.killed and "   /   kill recorded" or "   /   sighting only") or ""))
            shown=shown+1
            if shown>=5 then break end
        end
    end
    E:LoadAdaptivePack("AetherGuide_Explorer")
    E.MapSecrets:EnsureData()
    local list=A:Places(m)
    local n=0
    for _,v in ipairs(list) do if v.seen then n=n+1 end end
    if #list==0 then row("No verified list for this map. Check the Explorer pack.");return end
    row("Personal journal   /   "..n.." of "..#list.." listed discoveries on map "..m)
    for _,v in ipairs(list) do row((v.seen and "Recorded" or "Explore").."   /   "..v.name,pick(v.key)) end
end
local function restore()
    if not T:Available() then return end
    local a=AetherGuideCharDB.tripAtlas
    if type(a)=="table" and a.pin and a.zone and a.zone==map() and E.Collections:IsGoal(a.pin) then
        E.Collections:Ensure()
        A:Observe()
    end
end
E:RegisterCallback("ENGINE_READY",restore)
E:OnGameEvent("PLAYER_REGEN_ENABLED","TripAtlas",restore)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA","TripAtlas",function()
    if T.expedition then T.expedition.clue=nil end
    A.dismiss=nil;restore();E:FireEvent("TRIP_ATLAS_CHANGED")
end)
E:OnGameEvent("BAG_UPDATE_DELAYED","TripAtlas",function() A:Observe() end)
E:RegisterCallback("SETTING_CHANGED",function(k)
    if k~="mapSecrets" then return end
    if T.expedition then T.expedition.clue=nil end
    if allowed() then return end
    A.preview,A.others,A.query=nil,nil,nil
    E.MapSecrets:HideMap()
    if C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
    local t=AetherGuideCharDB and AetherGuideCharDB.connectedTrip
    if type(t)=="table" and type(t.outing)=="string" and t.outing:match("^secret:") then
        if T.target and T.target==E.MyPins.target then E.MyPins:Stop();T.target=nil end
    end
    E:FireEvent("TRIP_ATLAS_CHANGED")
end)
