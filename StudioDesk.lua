-- Studio keeps incomplete work outside the live guide registry. Reuse the
-- existing editor and codec, but snapshot the whole draft on each edit.
local E=AetherGuide
local T,ed=E.ConnectedTrip,E.RouteEditor
local D={undo={},redo={}}
E.StudioDesk=D
local function copy(t) return E:CopyRouteData(t) end
local function data()
    local c=AetherGuideCharDB
    if not c then return end
    if c.studioDrafts==nil and T:Available() then c.studioDrafts={list={},serial=0} end
    local a=c.studioDrafts
    if type(a)=="table" and type(a.list)=="table" and type(a.serial)=="number" and #a.list<=8 then return a end
end
D.Data=data
local function push(stack,item)
    stack[#stack+1]=item
    if #stack>(#item.guide.steps>300 and 3 or 12) then table.remove(stack,1) end
end
function D:Attached()
    if not self.work or self.work~=ed.work then return false end
    local a=data()
    return a and self.work and ed.work==self.work and a.list[a.current]==self.project
end
local function load(p,doc)
    ed.work=copy(doc.guide)
    ed.sel=doc.sel
    ed.undoStack,ed.undoOf={},nil
    ed.dirty,ed.originalId,ed.copyOf=false,nil,nil
    D.work,D.project=ed.work,p
    D.release=nil
    if D.shelf then D.shelf.compare=nil end
end
function D:Open(i)
    if not T:Available() or (ed.dirty and not self:Attached()) then return false end
    local a=data()
    local p=a and a.list[i]
    if type(p)~="table" or type(p.doc)~="table" or type(p.doc.guide)~="table" or type(p.doc.guide.steps)~="table" then return false end
    if a.current==i and self:Attached() then return true end
    if self.author and not self.author:Usable(p) then return false end
    if not pcall(load,p,p.doc) then return false end
    a.current=i
    self.undo,self.redo,self.removing={},{},nil
    self.filter,self.offset=nil,1
    return true
end
local function escort()
    local function stop(action,id,x,y,note)
        return {stepId=id,action=action,zoneMapId=1436,x=x,y=y,note=note}
    end
    local list={
        stop("TRAVEL","meet",55.6,47.4,"Meet at Sentinel Hill. Return to your own route if the party is delayed."),
        stop("CHECKLIST","ready",55.6,47.4,"Wait for both players. Confirm readiness in chat before accepting."),
        stop("ACCEPT","accept",55.6,47.4,"Accept The Defias Brotherhood from The Defias Traitor."),
        stop("COMPLETE","escort",38,77.5,"Stay with the Defias Traitor until the escort objective completes."),
        stop("TURNIN","return",56.2,47.5,"Return to Gryan Stoutmantle and verify your own hand-in.")
    }
    list[2].groupSize=2
    list[3].pre={142};list[3].preNeed=1
    for i=3,5 do list[i].questId=155 end
    return list
end
function D:New(title,template)
    if not T:Available() or ed.dirty or type(title)~="string" or not title:find("%S") or #title>90 or title:find("[%c|]") then return false end
    local a=data()
    if not a or #a.list>=8 then return false end
    a.serial=a.serial+1
    local id="draft_"..E.Now().."_"..a.serial
    local g={id=id,title=title,category="My Routes",faction=template and "Alliance" or "Both",
        minLevel=template and 14 or 1,maxLevel=60,steps=template and escort() or {}}
    local p={number=0,edit=1,serial=0,at=E.Now(),releases={},doc={guide=g,sel=template and 2 or nil}}
    a.list[#a.list+1]=p
    return self:Open(#a.list)
end
-- Numeric loopStart follows the same step through insertions and moves.
-- Never silently retarget a deleted loop start to its former neighbour.
function D:Capture(restoring)
    if not self:Attached() or not T:Available() then return false end
    local p,w=self.project,self.work
    local before,now={},{}
    for _,s in ipairs(p.doc.guide.steps) do if s.stepId then before[s.stepId]=s end end
    for i,s in ipairs(w.steps) do
        if not s.stepId then
            repeat p.serial=p.serial+1;s.stepId="local-"..p.serial until not before[s.stepId] and not now[s.stepId]
        end
        if now[s.stepId] then load(p,p.doc);return false end
        now[s.stepId]=i
    end
    for i,s in ipairs(w.steps) do
        local old=before[s.stepId]
        if not restoring and old and old.loopStart and s.loopStart==old.loopStart then
            local src=p.doc.guide.steps[old.loopStart]
            local index=src and now[src.stepId]
            if not index or index>i then
                load(p,p.doc)
                E:Print(E.L["That edit would break the gathering loop. Move or change the loop first."])
                return false
            end
            s.loopStart=index
        end
    end
    local ok,fresh=pcall(copy,w)
    if not ok or #w.steps>1000 then load(p,p.doc);E:Print(E.L["Draft limit reached. Previous version restored."]);return false end
    push(self.undo,p.doc)
    self.redo={}
    p.doc={guide=fresh,sel=ed.sel}
    p.edit,p.at=p.edit+1,E.Now()
    ed.dirty=false
    if self.shelf then self.shelf.compare=nil end
    self.release=nil
    return true
end
function D:Undo(redo)
    if not self:Attached() or not T:Available() then return false end
    local from,to=self.undo,self.redo
    if redo then from,to=to,from end
    if #from==0 then return false end
    local p=self.project
    push(to,p.doc)
    p.doc=table.remove(from)
    p.edit,p.at=p.edit+1,E.Now()
    load(p,p.doc)
    return true
end
function D:Select(i)
    if not T:Available() or not self:Attached() or not self.work.steps[i] then return false end
    ed.sel=i
    self.project.doc.sel=i
    return true
end
local numeric={factionId=true,standing=true,itemId=true,count=true,level=true,minLevel=true,skillTarget=true,skillCap=true,recipeId=true,
    loopStart=true,groupSize=true,questId=true,preNeed=true,zoneMapId=true,x=true,y=true}
local text={note=true,warn=true,skillName=true,dungeon=true,objective=true}
function D:Field(k,v)
    if not self:Attached() or not T:Available() or type(v)~="string" or #v>600 or v:find("[%c|]") then return false end
    local s=ed:Step()
    if self.author then
        local changed=self.author:Field(s,k,v)
        if changed~=nil then return changed end
    end
    if k=="credit" and #v<=160 then
        self.project.credit=v~="" and v or nil
        self.release=nil
        return true
    elseif k=="title" and v:find("%S") then self.work.title=v
    elseif not s then return false
    elseif k=="action" then return ed:Set(ed.sel,k,v:upper())
    elseif text[k] then s[k]=v~="" and v or nil
    elseif numeric[k] then
        local n=tonumber(v)
        if v~="" and (not n or n<0 or n>2147483647 or (k~="x" and k~="y" and n%1~=0)) then return false end
        if k=="loopStart" and n and (n<1 or n>ed.sel) then return false end
        s[k]=n
    elseif k=="pre" or k=="excl" or k=="eventQuests" then
        if v~="" and v:find("[^%d, ]") then return false end
        local ids={}
        for id in v:gmatch("%d+") do ids[#ids+1]=tonumber(id) end
        for _,id in ipairs(ids) do if id<1 or id>2147483647 then return false end end
        s[k]=#ids>0 and ids or nil
        if k=="pre" then s.preNeed=nil end
    else return false end
    return self:Capture()
end
local function rowsFor(rows,open)
    local function row(s,fn) rows[#rows+1]={text=s,onClick=fn} end
    local function doIt(fn,page)
        local p=D.project
        local rev,owner=p and p.edit,AetherGuideCharDB
        return function()
            if not T:Available() or owner~=AetherGuideCharDB or p~=D.project or (p and p.edit~=rev) then return end
            if not fn() then E:Print(E.L["Review the current draft, step and project limit."]) end
            open(page or "desk")
        end
    end
    return row,doIt
end
D.Rows=rowsFor
function D:Show(page)
    if T:Available() then return E.CampaignJourney:Open(page or "desk") end
end
E.ActivityPages.desk=function(_,rows,open)
    local row,act=rowsFor(rows,open)
    if not T:Available() then row("Open Studio outside combat.");return end
    local a=data()
    if not a then row("Draft storage unavailable. Saved work unchanged.");return end
    if not D:Attached() and a.current and not ed.dirty then D:Open(a.current) end
    row("Community Library and imports",function() open("shelf") end)
    if ed.dirty and not D:Attached() then row("Save your open route in the existing editor before switching projects.");return end
    if D.author then
        row("Templates and private timeline",function() open("authorStart") end)
        row("Recover a copy or inspect a bundled guide",function() open("authorRecover") end)
    end
    row("Create blank guide",act(function() return D:New("My route") end))
    row("Start Westfall Escort template",act(function() return D:New("Westfall Escort",true) end))
    row("Start Attunement to the Core template",act(function() return D:CoreDraft() end))
    if D:Attached() then
        local p=D.project
        row(D.work.title.."   /   Private edit "..p.edit.."   /   "..#D.work.steps.." steps")
        row("Saved locally   /   "..p.at.."   /   "..(p.test and p.test.edit==p.edit and "Tested this edit" or "Run tests"))
        row("Open route editor",function() E.ConceptA:OpenEmbedded("@routeeditor","Route editor") end)
        row("Add step after selection",act(function() return ed:Add() end,"deskStep"))
        if ed:Step() then row("Selected step "..ed.sel.."   /   "..ed:Step().action,function() open("deskStep") end) end
        if #D.undo>0 then row("Undo edit",act(function() return D:Undo() end)) end
        if #D.redo>0 then row("Redo edit",act(function() return D:Undo(true) end)) end
        if D.author then
            row("Scenario lab and profile comparison",function() open("authorTest") end)
            if #p.releases>0 then row("Compare with latest release",act(function() return D.shelf:Compare(p,p.releases[1]) end,"authorCompare")) end
        end
        row("Test quest stages by faction",function() open("deskCases") end)
        row("Run isolated tests",act(function() return D.trials:Run() end,"deskTest"))
        row("Review release",act(function() return D.shelf:Prepare() end,"deskRelease"))
        row("Credit   /   "..(p.credit or "Optional   /   /ag studio set credit NAME"))
        D.shelf:History(row,act)
        if D.removing==p and D.removeEdit==p.edit then
            row("Confirm removal of draft and its saved releases",act(function()
                if a.list[a.current]~=p then return false end
                table.remove(a.list,a.current)
                a.current=nil
                ed.work,ed.sel,ed.dirty,ed.undoStack=nil,nil,false,{}
                D.project,D.work,D.release,D.removing=nil,nil,nil,nil
                D.undo,D.redo={},{}
                return true
            end))
            row("Keep this project",act(function() D.removing=nil;return true end))
        else row("Review project removal",act(function() D.removing=p;D.removeEdit=p.edit;return true end)) end
        if D.author then D.author:Outline(row,act)
        else for i,s in ipairs(D.work.steps) do
            local j=i
            row(j.."   "..s.action.."   /   "..(s.note or "Add instructions"),act(function() return D:Select(j) end,"deskStep"))
        end end
    end
    row("Projects   /   "..#a.list.." of 8")
    for i,p in ipairs(a.list) do
        local j=i
        if D.author and not D.author:Usable(p) then row("Project "..j.." needs recovery. Original data retained.")
        else row("Open "..p.doc.guide.title.."   /   Edit "..p.edit,act(function() return D:Open(j) end)) end
    end
end
E.ActivityPages.deskStep=function(_,rows,open)
    local row,act=rowsFor(rows,open)
    row("Back to Studio projects",function() open("desk") end)
    if not D:Attached() or not ed:Step() then return end
    local s=ed:Step()
    row("Step "..ed.sel.."   /   "..s.action.."   /   "..s.stepId)
    row(s.note or "No instructions yet")
    if s.warn then row("Warning   /   "..s.warn) end
    if D.author then D.author:Tools(row,act,open,s) end
    row("Edit map, position, quest or note",function() E.ConceptA:OpenEmbedded("@stepedit","Edit step") end)
    row("/ag studio set FIELD VALUE   /   note, warn, pre, minLevel, groupSize")
    row("level, factionId, standing, dungeon, objective, preNeed")
    row("itemId, count, recipeId, skillName, skillTarget, skillCap, loopStart")
    row("Choose action   /   "..#E.GuideFormat.ACTIONS.." available")
    for _,v in ipairs(E.GuideFormat.ACTIONS) do
        local k=v
        row(k,act(function() return ed:Step()==s and D:Field("action",k) end,"deskStep"))
    end
end
function D:Command(rest)
    local word,arg=tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local page="desk"
    if self.author and self.author.commands[word] then
        if T:Available() then
            local ok,dest=self.author.commands[word](arg)
            if ok then self:Show(dest) else E:Print(dest or "Check the current Studio project and arguments.") end
        end
        return true
    end
    if word=="" then E:Print(E.L["Use /ag studio library for imports, /ag studio data for reference tools or /ag studio help for more commands."])
    elseif word=="library" then
        if #arg>64 or arg:find("[|%c]") then return true end
        self.shelf.filter=arg:lower()
        page="shelf"
    elseif word=="new" then
        if not self:New(arg) then E:Print(E.L["Enter a guide name and check the draft limit."]) end
    elseif word=="set" then
        local k,v=arg:match("^(%S+)%s*(.*)$")
        if not self:Field(k,v) then E:Print(E.L["Select a step and check the field name and value."]) end
        page="deskStep"
    elseif word=="trial" and self.trials:Run() then page="deskTest"
    elseif word~="" and word~="projects" then return false end
    self:Show(page)
    return true
end
