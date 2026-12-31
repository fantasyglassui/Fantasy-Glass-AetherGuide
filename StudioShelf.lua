-- Incoming text remains inert until the player selects an exact reviewed
-- copy. Never silently replace an installed route or start its first step.
local E=AetherGuide
local T,D=E.ConnectedTrip,E.StudioDesk
local L={}
D.shelf=L
local function safe(v) return tostring(v or ""):gsub("[|%c]"," "):sub(1,240) end
local function imported()
    return AetherGuideDB and AetherGuideDB.importedGuides or {}
end
local function revision(g)
    return type(g.publish)=="table" and tonumber(g.publish.revision) or 0
end
local function source(g) return E.CommunityGuides.SourceId(g) end
local function inspect(raw)
    local info=E.CommunityContent.Inspect(raw)
    if info.kind~="route" then return nil,"Only complete AG1 or AG2 guide data can be reviewed." end
    local g=info.guide
    if g.publish~=nil and type(g.publish)~="table" then return nil,"Check release metadata." end
    if g.source~=nil and type(g.source)~="table" then return nil,"Check source details." end
    if #g.steps>1000 then return nil,"Use a smaller review of at most 1000 steps." end
    local why=D.trials.Check(g)
    if why then return nil,why end
    if type(g.publish)=="table" and g.publish.hash then
        local check=E.StudioPro.Verify(g,raw)
        if not check or not check.matches then return nil,"Content differs from the supplied release. Ask for a new revision." end
    end
    local previous
    for id,text in pairs(imported()) do
        local old=E:GetGuide(id)
        if old and source(old)==source(g) and (not previous or revision(old)>revision(previous)) then previous=old end
    end
    local own=E:GetGuide(g.id)
    info.original=previous or own
    info.raw=raw
    info.source=source(g)
    info.version=revision(g)
    info.owner=AetherGuideDB
    info.slot=E.RouteEditor:UniqueId(("community_"..g.id):sub(1,156))
    info.changes={}
    if L.Classify then return L:Classify(info) end
    if info.original then
        local old={}
        for i,s in ipairs(info.original.steps) do old[s.stepId or i]=s end
        for j,s in ipairs(g.steps) do
            local key=s.stepId or j
            local prior=old[key]
            if not prior then info.changes[j]="Added"
            else
                local fields={}
                for _,k in ipairs({"action","questId","note","warn","x","y","zoneMapId","loopStart","groupSize","minLevel","itemId","count"}) do
                    if s[k]~=prior[k] then fields[#fields+1]=k end
                end
                if #fields>0 then info.changes[j]="Changed "..table.concat(fields,", ") end
            end
            old[key]=nil
        end
        info.removed=0
        for _ in pairs(old) do info.removed=info.removed+1 end
    end
    return info
end
-- The legacy multi-guide dialog still has its own preview and confirm
-- buttons. Refuse the entire paste if a row fails or the destination changed.
function L:BulkCheck(text)
    if not T:Available() then return false end
    local seen={}
    for line in text:gmatch("[^\r\n]+") do
        if line:find("%S") then
            local ok,r=pcall(inspect,line:gsub("^%s+",""):gsub("%s+$",""))
            if not ok or not r or r.original or r.block or r.existing or seen[r.guide.id] or seen[r.source] or imported()[r.guide.id] then return false end
            if r.linked or r.guide.pack then return false end
            seen[r.guide.id],seen[r.source]=true,true
        end
    end
    return next(seen)~=nil
end
function L:Stage(raw)
    if not T:Available() then return false end
    self.review=nil
    if type(raw)~="string" or #raw>1048576 or raw:gsub("[\r\n]+$",""):find("[\r\n]") then
        return false,"Review one guide at a time."
    end
    local ok,info,why=pcall(inspect,raw:gsub("[\r\n]+$",""))
    if not ok or not info then return false,safe(ok and why or "Cannot verify the incoming data.") end
    self.review=info
    return true
end
function L:Keep(r)
    if not T:Available() or not r or self.review~=r or r.owner~=AetherGuideDB then return false end
    if self.Classify and (r.payload~=r.raw or r.character~=AetherGuideCharDB or r.block or r.existing) then return false end
    local ok,fresh=pcall(inspect,r.raw)
    if not ok or not fresh or fresh.slot~=r.slot or fresh.original~=r.original then return false end
    if fresh.block or fresh.existing or fresh.previousText~=r.previousText then return false end
    local g=E.CommunityContent.Namespaced(fresh.guide,r.slot)
    g.source.id=fresh.source
    if g.autoSelect or g.protected or g.nextGuideId or g.pack then
        g.autoSelect=false
        if type(g.publish)=="table" then
            g.source.originalHash=g.publish.hash
            g.publish.hash=nil
        end
    end
    g.protected=nil
    g.pack=nil
    g.nextGuideId=nil
    local raw=E:ExportGuideToString(g)
    if not raw or E:GetGuide(g.id) or imported()[g.id] then return false end
    local accepted,result=E:ImportGuideString(raw,true)
    if not accepted then return false end
    self.last=result.id
    self.review=nil
    return true
end
function L:Prepare()
    if not D:Attached() or not T:Available() then return false end
    local p=D.project
    if not p.test or p.test.edit~=p.edit or p.test.err then
        E:Print(E.L["Run and review tests on the current draft first."])
        return false
    end
    if D.author and (not p.test.exact or p.test.stamp~=E:StepContentFingerprint(p.doc.guide)
        or E.ShareCodec.encode(D.work)~=E.ShareCodec.encode(p.doc.guide)) then
        E:Print(E.L["Draft or test version changed. Run the tests again."])
        return false
    end
    local g=E:CopyRouteData(p.doc.guide)
    if type(p.prior)=="table" then
        local a=E.CommunityContent.Attribution({publish=p.prior})
        if a.sharing=="none" or a.sharing=="ask" then
            E:Print(E.L["The original has sharing restrictions. Keep this copy private."])
            return false
        end
    end
    local blockers,warnings=E.StudioPro.PublishCheck(g)
    if #blockers>0 then E:Print(safe(blockers[1]));return false end
    g.autoSelect=false
    local hash=E.StudioPro.ContentHash(g)
    if not hash then return false end
    local author=E.StudioPro.Store().author
    local mine=E.CommunityContent.Mine()
    g.publish={revision=p.number+1,hash=hash,date=E.Now(),origin="Studio",engine=E.ENGINE_VERSION,
        attribution={credit=p.credit,sharing=mine.sharing,terms=mine.terms},
        author=type(author)=="string" and safe(author):sub(1,48) or nil}
    if type(p.prior)=="table" then g.publish.basedOn={id=p.origin,revision=p.prior.revision} end
    local notes=E.CommunityContent.PublishExtra(g.publish,g,p.prior)
    for _,line in ipairs(notes) do warnings[#warnings+1]=line end
    g.publish.attribution=g.publish.attribution or {}
    g.publish.attribution.credit=p.credit or g.publish.attribution.credit
    local raw=E:ExportGuideToString(g)
    if not raw or #raw>1048576 then return false end
    D.release={payload=raw,author=g.publish.author,credit=p.credit,warnings=warnings,project=p,edit=p.edit,n=p.number+1,raw=raw}
    return true
end
function L:Freeze(r)
    if not T:Available() or not D:Attached() or not r or r~=D.release or D.project~=r.project
        or r.edit~=D.project.edit or r.n~=D.project.number+1 or r.raw~=r.payload then return false end
    local p=D.project
    local check=E:ParseGuideString(r.raw)
    local verification=check and E.StudioPro.Verify(check,r.raw)
    if not verification or not verification.matches or verification.revision~=r.n then return false end
    table.insert(p.releases,1,{raw=r.raw,n=r.n,edit=r.edit})
    if #p.releases>5 then table.remove(p.releases) end
    p.number=r.n
    D.release=nil
    return true
end
function L:Restore(p,r)
    if not T:Available() or not D:Attached() or D.project~=p then return false end
    local found=false
    for _,s in ipairs(p.releases) do if s==r then found=true end end
    if not found then return false end
    local g=E:ParseGuideString(r.raw)
    local verification=g and E.StudioPro.Verify(g,r.raw)
    if not verification or not verification.matches or g.id~=p.doc.guide.id then return false end
    g.publish=nil
    E.RouteEditor.work=g
    D.work=g
    E.RouteEditor.sel=1
    return D:Capture(true)
end
local function copyText(r)
    if T:Available() and E.OpenCopyText then E.OpenCopyText("Guide data   /   revision "..r.n,r.raw) end
end
function L:History(row,act)
    local p=D.project
    for _,s in ipairs(p.releases) do
        local r=s
        row("Copy revision "..r.n.."   /   manual AG2 text",function() copyText(r) end)
        row("Restore revision "..r.n.." to draft   /   Undo available",act(function() return L:Restore(p,r) end))
    end
end
E.ActivityPages.deskRelease=function(_,rows,open)
    local row,act=D.Rows(rows,open)
    row("Back to projects",function() open("desk") end)
    local r=D.release
    if not D:Attached() or not r or r.project~=D.project or r.edit~=D.project.edit then row("Review this draft again.");return end
    row(D.work.title.."   /   Revision "..r.n.."   /   "..#D.work.steps.." steps")
    row("Author   /   "..(r.author or "Not supplied").."   /   Credit   /   "..(r.credit or "Not supplied"))
    row("Simulated only   /   "..#r.raw.." bytes of guide data and release metadata")
    for _,w in ipairs(r.warnings or {}) do row(safe(w)) end
    row("Check instructions and credits for private details before sharing. No automatic delivery.")
    if D.author then
        local g=E:ParseGuideString(r.raw)
        if g then
            row("Payload   /   AG2   /   "..safe(g.faction).."   /   "..safe(g.minLevel).."-"..safe(g.maxLevel))
            for _,line in ipairs(E.CommunityContent.LicenceLines(g)) do row(safe(line)) end
            row("Only this guide and its release metadata. Private timeline, test results and character progress stay local.")
        end
    end
    row("Keep release locally   /   newest five retained",act(function() return L:Freeze(r) end))
    row("Preview text",function() if D.release==r then copyText(r) end end)
end
E.ActivityPages.shelf=function(_,rows,open)
    local row=D.Rows(rows,open)
    row("Studio projects",function() open("desk") end)
    if D.author then row("Saved guides, favorites, archive and pending texts",function() open("libraryHome") end) end
    row("Review pasted guide",function()
        if T:Available() then E.ConceptA:ShowExchange("import","Review one guide","");L.pasting=true end
    end)
    if L.review then row("Resume pending review",function() open("shelfReview") end) end
    row("Local library   /   Select to review. Use Guides to play a saved copy.")
    local keys={}
    row("Search   /   /ag studio library WORD   /   Omit WORD to clear")
    for id,text in pairs(imported()) do
        local g=E:GetGuide(id)
        if type(text)=="string" and (not L.filter or ((g and g.title or "").." "..id):lower():find(L.filter,1,true)) then
            keys[#keys+1]=id
        end
    end
    table.sort(keys)
    for _,k in ipairs(keys) do
        local id=k
        local g=E:GetGuide(id)
        row(safe(g and g.title or id).."   /   "..safe(id),function()
            local ok,err=L:Stage(imported()[id])
            if ok then open("shelfReview") else E:Print(err or "Review unavailable.") end
        end)
    end
    if #keys==0 then row("No local imports yet.") end
end
E.ActivityPages.shelfReview=function(_,rows,open)
    local row=D.Rows(rows,open)
    local r=L.review
    if not r or not T:Available() or r.owner~=AetherGuideDB or (r.character and r.character~=AetherGuideCharDB) then row("Review unavailable.");return end
    local g=r.guide
    row("Cancel review",function() if L.review==r then L.review=nil end;open("shelf") end)
    row(safe(g.title).."   /   "..safe(r.source).."   /   Revision "..r.version)
    row((r.library and r.library.reviewed) and "Exact catalog review found" or "Unreviewed copy   /   Verify the source")
    if L.Details then L:Details(r,row,open) end
    if r.original then
        local before=revision(r.original)
        row("Existing revision "..before.."   /   "..r.removed.." steps removed in this comparison")
        if r.version<=before then row("Same or older revision. Existing progress remains separate.") end
    end
    for _,ls in ipairs({r.compat or {},r.licence or {}}) do
        for _,line in ipairs(ls) do row(safe(line)) end
    end
    for _,v in ipairs(r.findings or {}) do row("Review   /   "..safe(v.text)) end
    row("The copy has no automatic next guide. Your active route stays selected.")
    for i=r.start or 1,math.min(#g.steps,(r.start or 1)+19) do
        local s=g.steps[i]
        row(i.."   "..s.action..(s.questId and s.questId>0 and " #"..s.questId or "").."   "..safe(s.note))
        if s.pre and #s.pre>0 then row("Requires   /   "..table.concat(s.pre,", ")) end
        if s.warn then row("Warning   /   "..safe(s.warn)) end
        if r.changes[i] then row(r.changes[i]) end
    end
    if r.block or r.existing then return end
    row("Import as separate copy   /   "..safe(r.slot),function()
        if L:Keep(r) then open("shelf") else E:Print(E.L["The library changed. Check the guide again."]) end
    end)
end
