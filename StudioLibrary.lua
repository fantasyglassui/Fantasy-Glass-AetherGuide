-- Work on the exact text outside the guide registry until the player
-- chooses a separate copy. No posted revision grants review status.
local E=AetherGuide
local D,T=E.StudioDesk,E.ConnectedTrip
local A,L=D.author,D.shelf
local function version(g)
    return type(g.publish)=="table" and tonumber(g.publish.revision) or 0
end
local function fields(a,b,header)
    local changed={}
    local function check(k)
        if header and (k=="steps" or k=="source" or k=="id") then return end
        local x,y=a[k],b[k]
        if x~=y and (type(x)~="table" or type(y)~="table" or E.ShareCodec.encode(x)~=E.ShareCodec.encode(y)) then
            changed[#changed+1]=A.Safe(k)
        end
    end
    for k in pairs(a) do check(k) end
    for k in pairs(b) do if a[k]==nil then check(k) end end
    table.sort(changed)
    return table.concat(changed,", ")
end
local function start(left,right)
    local r={changes={},header=fields(left,right,true),positions={},old={},used={},rows={},checked=0,left=left,right=right}
    for i,s in ipairs(left.steps) do
        if s.stepId then r.old[s.stepId]=r.old[s.stepId] and -1 or i end
    end
    return r
end
local function advance(r,count)
    local left,right,old,used=r.left,r.right,r.old,r.used
    if not left then return false end
    local last=math.min(#right.steps,r.checked+count)
    for i=r.checked+1,last do
        local s=right.steps[i]
        local j=old[s.stepId]
        if not s.stepId and left.steps[i] and not left.steps[i].stepId then j=i end
        if j and j>0 and not used[j] then
            used[j]=true
            if s.stepId then r.positions[j]=i end
            local diff=fields(left.steps[j],s)
            if j~=i then diff="position "..j.." to "..i..(diff~="" and ", "..diff or "") end
            if diff~="" then r.changes[i]="Changed "..diff end
        else r.changes[i]="Added or unresolved" end
        if r.changes[i] then r.rows[#r.rows+1]=i end
    end
    r.checked=last
    if last==#right.steps then
        r.removed=0
        for i in ipairs(left.steps) do if not used[i] then r.removed=r.removed+1 end end
        r.old,r.used,r.left,r.right=nil,nil,nil,nil
    end
    return true
end
function L.Diff(left,right)
    local r=start(left,right)
    advance(r,#right.steps)
    return r
end
function L:Compare(p,release)
    self.compare=nil
    if not T:Available() or not D:Attached() or D.project~=p or release~=p.releases[1] or not release then return false end
    local g=E:ParseGuideString(release.raw)
    if not g or g.id~=D.work.id then return false end
    local check=E.StudioPro.Verify(g,release.raw)
    if not check or not check.matches then return false end
    local r=start(g,p.doc.guide)
    r.edition,r.project,r.edit,r.page=release,p,p.edit,1
    advance(r,100)
    self.compare=r
    return true
end
A.Page("authorCompare",function(row,act)
    local r=L.compare
    if not D:Attached() or not r or r.project~=D.project or r.edit~=D.project.edit or r.edition~=D.project.releases[1] then
        row("Edition changed. Compare again.");return
    end
    row("Close comparison and keep draft",act(function() L.compare=nil;return true end))
    if r.left then
        row(r.checked.." of "..#r.right.steps.." checked   /   Review next 100",act(function()
            return L.compare==r and advance(r,100)
        end,"authorCompare"))
    end
    row("Revision "..r.edition.n.." to edit "..r.edit.."   /   "..#r.rows.." changed or added   /   "..(r.removed and r.removed.." removed" or "Partial"))
    if r.header~="" then row("Guide fields   /   "..r.header) end
    for j=r.page,math.min(#r.rows,r.page+A.pageSize-1) do
        local i=r.rows[j]
        row(i.."   /   "..r.changes[i],act(function() return D:Select(i) end,"deskStep"))
    end
    if r.page>1 then row("Previous changes",act(function() r.page=r.page-A.pageSize;return true end,"authorCompare")) end
    if #r.rows>=r.page+A.pageSize then row("Next changes",act(function() r.page=r.page+A.pageSize;return true end,"authorCompare")) end
end)
function L:Classify(r)
    local g=r.guide
    r.character,r.payload,r.start=AetherGuideCharDB,r.raw,1
    r.legacy=r.raw:match("^%s*AG1:")~=nil
    if g.protected then r.block="Protected edition. Keep the original reference." end
    if type(g.publish)=="table" and g.publish.revision~=nil and
        (r.version<=0 or r.version%1~=0 or r.version>999999999) then r.block="Invalid release number." end
    for _,line in ipairs(E.CommunityContent.CompatRows(g)) do
        if line.what=="addon" and line.fits==false then r.block="Newer client required." end
    end
    if g.autoSelect or g.nextGuideId then r.linked=true end
    local imported=AetherGuideDB.importedGuides or {}
    local prior=r.original
    if prior then
        r.previousText=imported[prior.id]
        local left=r.previousText and E:ParseGuideString(r.previousText) or prior
        local diff=L.Diff(left,g)
        r.changes,r.removed,r.header=diff.changes,diff.removed,diff.header
        local _,n,current=E:GetActiveStep()
        if prior==current then r.active=n;r.resume=diff.positions[n] end
    end
    if r.version>0 then
        local fingerprint
        for id,raw in pairs(imported) do
            local saved=E:GetGuide(id)
            if saved and E.CommunityGuides.SourceId(saved)==r.source and version(saved)==r.version then
                fingerprint=fingerprint or E.StudioPro.ContentHash(g)
                local stored=E:ParseGuideString(raw)
                local hash=stored and E.StudioPro.ContentHash(stored)
                if not hash or hash~=fingerprint or (stored.publish and stored.publish.author)~=(g.publish and g.publish.author) then
                    r.block="Conflict   /   Same source and revision with different content or author."
                else r.existing=id end
            end
        end
    elseif r.previousText==r.raw then r.existing=prior.id end
    return r
end
function L:Details(r,row,open)
    local g=r.guide
    row("Source claim   /   "..A.Safe(g.publish and g.publish.author or "Unknown").."   /   "..A.Safe(g.purpose or "Purpose unspecified"))
    if r.legacy then row("Legacy AG1   /   Check missing conditions and IDs before keeping an AG2 copy.") end
    if r.header and r.header~="" then row("Guide fields   /   "..r.header) end
    if r.active then
        row("Active step "..r.active.."   /   "..(r.resume and "Matching ID at "..r.resume or "Verify position manually"))
        row("Finish this edition or check personal quest status before changing routes.")
    end
    if r.linked then row("This guide declares automatic selection or a next chapter. The local copy disables both.") end
    if r.block then row(r.block) end
    if r.existing then row("Already saved   /   "..A.Safe(r.existing)) end
    row("Keep text for later review",function()
        if L.review~=r or not T:Available() or r.character~=AetherGuideCharDB then return end
        local a=D.Data()
        a.inbox=a.inbox or {}
        for _,entry in ipairs(a.inbox) do if entry==r.payload then open("libraryHome");return end end
        if #a.inbox>=4 then E:Print(E.L["Review or remove one of the four pending texts first."]);return end
        table.insert(a.inbox,r.payload)
        L.review=nil;open("libraryHome")
    end)
    local function jump(delta)
        return function()
            if L.review==r and T:Available() and r.character==AetherGuideCharDB then
                r.start=math.max(1,math.min(#g.steps,r.start+delta));open("shelfReview")
            end
        end
    end
    row("Steps "..r.start.." to "..math.min(#g.steps,r.start+A.pageSize-1).." of "..#g.steps)
    if r.start>1 then row("Previous steps",jump(-A.pageSize)) end
    if r.start+A.pageSize<=#g.steps then row("Next steps",jump(A.pageSize)) end
end
local function mark(key,id)
    local a=D.Data()
    a[key]=a[key] or {}
    local t=a[key]
    if t[id] then t[id]=nil;return true end
    local n=0
    for _ in pairs(t) do n=n+1 end
    if n>=100 then return false end
    t[id]=true
    return true
end
A.Page("libraryHome",function(row,act,open)
    local a=D.Data()
    row("Search saved guides and review pasted text",function() open("shelf") end)
    row("My work   /   "..#a.list.." private projects",function() open("desk") end)
    row("To review   /   Kept locally. No guide is installed from this list.")
    for i,txt in ipairs(a.inbox or {}) do
        local n,raw=i,txt
        if type(raw)=="string" then
            row("Review pending "..n.."   /   "..#raw.." bytes",act(function()
                return a.inbox[n]==raw and L:Stage(raw)
            end,"shelfReview"))
            row("Forget pending text "..n,act(function()
                if a.inbox[n]~=raw then return false end
                table.remove(a.inbox,n);return true
            end,"libraryHome"))
        end
    end
    local items={}
    for id,raw in pairs(AetherGuideDB.importedGuides or {}) do
        local g=E:GetGuide(id)
        if g and type(raw)=="string" then
            local fav=a.favorites and a.favorites[id]
            local archived=a.archived and a.archived[id]
            items[#items+1]={id=id,g=g,raw=raw,group=archived and "Archived" or fav and "Favorite" or "Saved"}
        end
    end
    table.sort(items,function(x,y)
        if x.group==y.group then return x.id<y.id end
        return x.group<y.group
    end)
    row("Installed review entries   /   "..E.CommunityGuides.Count().."   /   Only exact matches carry a review")
    for _,entry in ipairs(items) do
        local id,g,raw=entry.id,entry.g,entry.raw
        local st=E.CommunityGuides.Status(g,raw)
        row(entry.group.."   /   "..A.Safe(g.title).."   /   Revision "..version(g),act(function()
            return AetherGuideDB.importedGuides[id]==raw and L:Stage(raw)
        end,"shelfReview"))
        local attr=E.CommunityContent.Attribution(g)
        if not g.protected and (attr.sharing=="credit" or attr.sharing=="free") then
            row("Edit a separate copy with credits",act(function()
                if AetherGuideDB.importedGuides[id]~=raw then return false end
                local copy=E:ParseGuideString(raw)
                return copy and A:Fork(copy,E.CommunityGuides.SourceId(copy))
            end))
        end
        row((st and st.reviewed and "Exact catalogue review" or "Unreviewed")..(st and st.newer and "   /   Later revision listed" or ""))
        row(a.favorites and a.favorites[id] and "Remove favorite" or "Mark favorite",act(function() return mark("favorites",id) end,"libraryHome"))
        row(a.archived and a.archived[id] and "Restore listing" or "Archive listing",act(function() return mark("archived",id) end,"libraryHome"))
    end
end)
