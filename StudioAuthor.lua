-- All writes belong to a character draft or a private annotation.
local E=AetherGuide
local D,T,ed=E.StudioDesk,E.ConnectedTrip,E.RouteEditor
local A={commands={},pageSize=20}
D.author=A
local function text(s,n) return type(s)=="string" and #s<=n and not s:find("[|%c]") end
function A.Safe(s) return tostring(s or ""):gsub("[|%c]"," ") end
function A.Input(prefix)
    if ChatFrame_OpenChat then return function() ChatFrame_OpenChat("/ag studio "..prefix.." ") end end
end
function A:Usable(p)
    if type(p)~="table" or type(p.releases)~="table" or type(p.doc)~="table" or type(p.edit)~="number"
        or type(p.number)~="number" or type(p.serial)~="number" then return false end
    local g=p.doc.guide
    if type(g)~="table" or type(g.title)~="string" or type(g.steps)~="table" or #g.steps>1000 then return false end
    for _,s in ipairs(g.steps) do if type(s)~="table" or type(s.action)~="string" then return false end end
    return true
end
local function active() return T:Available() and D:Attached() end
function A.Page(key,fn)
    E.ActivityPages[key]=function(_,rows,open)
        local row,act=D.Rows(rows,open)
        row("Back to Studio",function() open("desk") end)
        if T:Available() then fn(row,act,open) end
    end
end
local gates={class=true,race=true,faction=true,choice=true}
local flags={optional=true,gameWaypoint=true,oneTime=true}
local numbers={instanceId=true,objectiveSlot=true,radius=true,minSkill=true,stageTarget=true}
function A:Field(s,k,v)
    if k=="purpose" then D.work.purpose=v~="" and v or nil
    elseif k=="side" then
        if v~="Alliance" and v~="Horde" and v~="Both" then return false end
        D.work.faction=v
    elseif k=="range" then
        local lo,hi=v:match("^(%d+) +(%d+)$")
        lo,hi=tonumber(lo),tonumber(hi)
        if not lo or lo<1 or hi<lo or hi>60 then return false end
        D.work.minLevel,D.work.maxLevel=lo,hi
    elseif not s then return end
    if k=="purpose" or k=="side" or k=="range" then return D:Capture() end
    if gates[k] then
        local list={}
        for x in v:gmatch("[^, ]+") do
            if k=="faction" and x~="Horde" and x~="Alliance" then return false end
            list[#list+1]=x
        end
        if #list>100 then return false end
        s[k]=#list>1 and list or list[1]
    elseif flags[k] then
        if v=="on" then s[k]=true elseif v=="off" then s[k]=false elseif v=="" then s[k]=nil else return false end
    elseif numbers[k] then
        local n=tonumber(v)
        if v~="" and (not n or n<1 or n%1~=0 or n>2147483647) then return false end
        s[k]=n
    elseif k=="fallback" or k=="landmark" then s[k]=v~="" and v or nil
    else return end
    return D:Capture()
end
function A:Point(map,x,y,kind)
    if not active() or not ed:Step() or not text(kind,80) or kind=="" then return false end
    local s=ed:Step()
    if not map or not x or not y or not E:ValidateWaypoint({action="TRAVEL",zoneMapId=map,x=x,y=y}) then return false end
    s.zoneMapId,s.x,s.y,s.coordUnit,s.gameWaypoint,s.landmark=map,x,y,"percent",nil,kind
    return D:Capture()
end
A.commands.point=function(v)
    local m,x,y,k=v:match("^(%d+) +([%d.]+) +([%d.]+) +(.+)$")
    return A:Point(tonumber(m),tonumber(x),tonumber(y),k),"deskStep"
end
A.commands.step=function(s)
    if active() and D:Select(tonumber(s)) then D.filter=nil;D.offset=math.floor((ed.sel-1)/A.pageSize)*A.pageSize+1;return true,"deskStep" end
end
A.commands.find=function(s)
    if not active() or not text(s,90) then return false end
    D.filter,D.offset=s:lower(),1
    return true,"desk"
end
A.commands.move=function(s)
    if active() and ed:Step() and D.work.steps[tonumber(s)] then return ed:MoveTo(ed.sel,tonumber(s)) end
end
A.commands.branch=function(s)
    local q,opts=s:match("^([^?]+%?) +(.+)$")
    if not active() or not q or not text(s,200) or not E.GuideStudio.AddPath(D.work,q,opts) then return false end
    return D:Capture(),"deskStep"
end
function A:Tools(row,act,open,s)
    row("Preview tracker, language and warnings",function() open("authorPreview") end)
    row("Place marker   /   map x y purpose",A.Input("point"))
    if s.zoneMapId and s.x and s.y then row(("Map %d   /   %.2f, %.2f   /   %s"):format(s.zoneMapId,s.x,s.y,s.landmark or s.coordUnit or "percent")) end
    row("Move to position",A.Input("move"))
    row("Create paths   /   Question? First, Second",A.Input("branch"))
    for _,c in ipairs(D.work.choices or {}) do
        for _,item in ipairs(c.options) do
            local id=item.id
            row("Use path   /   "..A.Safe(id),act(function() return s==ed:Step() and D:Field("choice",id) end,"deskStep"))
        end
    end
    row("Guide   /   set side, range, purpose or title",A.Input("set"))
    for _,k in ipairs({"note","warn","fallback","pre","excl","class","race","faction","choice","optional","oneTime","gameWaypoint","instanceId","eventQuests"}) do
        local v=s[k]
        if type(v)=="table" then v=table.concat(v,", ") end
        row("Set "..k.."   /   "..A.Safe(v==nil and (flags[k] and "on or off" or "unset") or v),A.Input("set "..k))
    end
end
function A:Outline(row,act)
    local indexes={}
    local query=D.filter or ""
    for i,s in ipairs(D.work.steps) do
        if query=="" or (s.action.." "..(s.questId or "").." "..(s.note or "").." "..(s.stepId or "")):lower():find(query,1,true) then
            indexes[#indexes+1]=i
        end
    end
    local count=#indexes
    local first=math.max(1,math.min(D.offset or 1,math.floor((count-1)/self.pageSize)*self.pageSize+1))
    local last=math.min(count,first+self.pageSize-1)
    row("Find step   /   "..count.." results   /   "..query,A.Input("find"))
    if query~="" then row("Clear search",act(function() return A.commands.find("") end)) end
    row("Go to step number",A.Input("step"))
    if first>1 then row("Previous steps",act(function() D.offset=first-self.pageSize;return true end)) end
    for j=first,last do
        local i=indexes[j]
        local s=D.work.steps[i]
        row(i.."   "..s.action.."   /   "..A.Safe(s.note or "Add instructions"):sub(1,150),act(function() return D:Select(i) end,"deskStep"))
    end
    if last<count then row("Next steps",act(function() D.offset=last+1;return true end)) end
end

-- Clone the entire typed document, including fields the basic editor does
-- not display. Never assign a new id or change a release on the source.
function A:Fork(g,origin)
    if not T:Available() or type(g)~="table" or g.protected or type(g.title)~="string" or type(g.steps)~="table" or #g.steps>1000
        or (g.publish~=nil and type(g.publish)~="table") then return false end
    local ok,c=pcall(E.CopyRouteData,E,g)
    if not ok then return false end
    local ids={}
    for _,s in ipairs(c.steps) do
        if type(s)~="table" or type(s.action)~="string" or ids[s.stepId] then return false end
        if s.stepId then ids[s.stepId]=true end
    end
    for i,s in ipairs(c.steps) do
        if not s.stepId then
            local key="copy-"..i
            while ids[key] do key=key.."-" end
            s.stepId=key;ids[key]=true
        end
    end
    if not D:New("Recovered project") then return false end
    local p=D.project
    local attr=c.publish and c.publish.attribution
    if type(attr)=="table" and text(attr.credit,160) then p.credit=attr.credit end
    p.origin=origin
    p.prior=c.publish
    c.id,c.source,c.publish,c.autoSelect=D.work.id,nil,nil,false
    p.doc={guide=c,sel=#c.steps>0 and 1 or nil}
    D.work=nil
    return D:Open(D.Data().current)
end
function A:Recover(raw,id,strict)
    if type(raw)~="string" then return false end
    local g=E:ParseGuideString(raw)
    if not g or g.id~=id or g.protected or (g.publish~=nil and type(g.publish)~="table") then return false end
    if strict or g.publish and g.publish.hash then
        local ok,v=pcall(E.StudioPro.Verify,g,raw)
        if not ok or not v or not v.matches then return false end
    end
    return self:Fork(g,id)
end
-- A saved in-progress timeline represents an interrupted session. Recover
-- the existing points without enabling collection on the new character load.
E:RegisterCallback("ENGINE_READY",function()
    local r=AetherGuideCharDB and AetherGuideCharDB.routeRecording
    if not E.saveBlocked and type(r)=="table" and r.recording==true then
        r.recording=false
        r.interrupted=true
        E.Recorder:Listen()
    end
end)
local function recording()
    local r=AetherGuideCharDB.routeRecording
    if type(r)=="table" and type(r.steps)=="table" and not r.recording and #r.steps>0 and #r.steps<=500 then return r end
end
function A:Trim(lo,hi)
    self.cut=nil
    local r=recording()
    if not T:Available() or not r or not lo or not hi or lo%1~=0 or hi%1~=0 or lo<1 or hi>#r.steps or hi<lo then return false end
    local steps={}
    for i=lo,hi do
        local s=r.steps[i]
        if type(s)~="table" or not E:ValidateWaypoint(s) or (s.x==0 and s.y==0) then return false end
        -- Only the reviewed event and waypoint cross the private boundary.
        steps[#steps+1]={action=s.action,questId=s.questId,zoneMapId=s.zoneMapId,x=s.x,y=s.y,
            coordUnit=s.coordUnit,objectiveSlot=s.objectiveSlot,stepId="point-"..i}
    end
    self.cut={owner=AetherGuideCharDB,r=r,lo=lo,hi=hi,steps=steps,source=E:StepContentFingerprint(r.steps)}
    return true
end
function A:CommitCut(v)
    if not v or self.cut~=v or v.r~=recording() or v.owner~=AetherGuideCharDB
        or E:StepContentFingerprint(v.r.steps)~=v.source then return false end
    if not self:Fork({title="Selected timeline",steps=v.steps,category="My Routes",faction="Both"},"timeline") then return false end
    self.cut=nil
    return true
end
A.commands.trim=function(s)
    local i,j=s:match("^(%d+) +(%d+)$")
    if A:Trim(tonumber(i),tonumber(j)) then return true,"authorRecording" end
    return false,"Select a continuous range of valid points in a stopped timeline."
end
A.Page("authorRecording",function(row,act)
    local r=recording()
    if not r then row("No stopped timeline available. Recording stays off.");return end
    if r.interrupted then row("Interrupted timeline recovered. Recording is off.") end
    row(#r.steps.." original points   /   Enter first and last",A.Input("trim"))
    local v=A.cut
    if v and v.r==r then
        row("Copy "..v.lo.." through "..v.hi.." into a new draft",act(function() return A:CommitCut(v) end))
        row("Only actions, objectives and locations. Write fresh public instructions.")
        row("Discard selection",act(function() A.cut=nil;return true end,"authorRecording"))
    end
    for i,s in ipairs(r.steps) do
        if type(s)=="table" then row(i.."   /   "..A.Safe(s.action).."   /   Map "..A.Safe(s.zoneMapId).."   /   "..A.Safe(s.note)) end
    end
end)

local starts={
    {"Optional trip","TRAVEL","CHECKLIST","TRAVEL"},
    {"Profession milestone","LEARN_PROFESSION","TRAIN_RANK","SKILL_TARGET"},
    {"Discovery trail","TRAVEL","TRAVEL","CHECKLIST"},
    {"Group outing","TRAVEL","CHECKLIST","INSTANCE","BOSS","TRAVEL"}
}
A.Page("authorStart",function(row,act,open)
    row("Trim an existing private timeline",function() open("authorRecording") end)
    row("Starter drafts have no invented coordinates. Fill in each location and requirement.")
    for _,v in ipairs(starts) do
        local t=v
        row("Start "..t[1],act(function()
            if not D:New(t[1]) then return false end
            local g=D.work
            g.purpose=t[1]
            for j=2,#t do
                local s={action=t[j],stepId="start-"..j}
                if t[1]=="Group outing" and t[j]=="CHECKLIST" then s.groupSize=2 end
                g.steps[#g.steps+1]=s
            end
            ed.sel=1
            return D:Capture()
        end))
    end
end)
-- A protected chapter is referenced by key. Its steps never enter an
-- editable or shareable draft. A changed row needs a new confirmation.
function A:Reference(id,query)
    if not T:Available() or not text(id,200) or not text(query,90) then return false end
    if not E:GetGuide(id) then E:EnsureGuideLoaded(id) end
    local g=E:GetGuide(id)
    if not g or not g.protected or not g.steps then return false end
    self.ref={g=g,c=AetherGuideCharDB,query=query:lower(),offset=1}
    return true
end
local function current(r)
    return r and r==A.ref and T:Available() and r.c==AetherGuideCharDB and E:GetGuide(r.g.id)==r.g
end
A.commands.reference=function(s)
    local id,q=s:match("^(%S+) *(.*)$")
    if A:Reference(id,q) then return true,"authorReference" end
    return false,"Check the guide ID and its content pack."
end
A.commands.annotate=function(s)
    local r=A.ref
    local i,note=s:match("^(%d+) *(.*)$")
    i=tonumber(i)
    if not current(r) or not i or not r.g.steps[i] or not text(note,600) then return false end
    local a=D.Data()
    local k=r.g.id.."/"..i
    a.margins=a.margins or {}
    local count=0
    for _ in pairs(a.margins) do count=count+1 end
    if count>=100 and not a.margins[k] then return false end
    a.margins[k]=note~="" and {text=note,key=E:StepContentFingerprint(r.g.steps[i])} or nil
    return true,"authorReference"
end
A.Page("authorReference",function(row,act)
    local r=A.ref
    if not current(r) then row("Reference unavailable. Personal notes retained.");return end
    local g=r.g
    local found={}
    for i,s in ipairs(g.steps) do
        if (s.action.." "..(s.note or "").." "..(s.questId or "")):lower():find(r.query,1,true) then found[#found+1]=i end
    end
    row(#found.." of "..#g.steps.." steps   /   Private annotations only",A.Input("reference "..g.id))
    for j=r.offset,math.min(#found,r.offset+A.pageSize-1) do
        local i=found[j]
        local s=g.steps[i]
        local a=(D.Data().margins or {})[g.id.."/"..i]
        row(i.."   /   "..s.action.."   /   "..A.Safe(s.note),A.Input("annotate "..i))
        if a then row((a.key==E:StepContentFingerprint(s) and "Personal note" or "Original changed   /   Verify note").."   /   "..A.Safe(a.text)) end
    end
    local function jump(delta) return act(function()
        if not current(r) then return false end
        r.offset=math.max(1,r.offset+delta);return true
    end,"authorReference") end
    if r.offset>1 then row("Previous results",jump(-A.pageSize)) end
    if r.offset+A.pageSize<=#found then row("Next results",jump(A.pageSize)) end
    row("Close reference",act(function() A.ref=nil;return true end))
end)
A.Page("authorRecover",function(row,act)
    row("Inspect a protected guide   /   ID and optional search",A.Input("reference"))
    row("Open Herbalism 48-55 as reference",act(function()
        return A:Reference("herbalism_horde_endgame_48_55","")
    end,"authorReference"))
    row("Recover an earlier edition in a separate project")
    local function version(id,raw,label,strict)
        if type(raw)~="string" then row("Snapshot unavailable   /   Original retained");return end
        row(label.."   /   "..#raw.." bytes",act(function() return A:Recover(raw,id,strict) end))
    end
    for i,p in ipairs(D.Data().list) do
        if A:Usable(p) then
            local g=p.doc.guide
            for _,v in ipairs(p.releases) do
                if type(v)=="table" then version(g.id,v.raw,"Project "..i.."   /   Revision "..A.Safe(v.n),true) end
            end
        end
    end
    for id in pairs(AetherGuideDB.guideVersions or {}) do
        for i,v in ipairs(E.GuideStudio:Versions(id)) do
            version(id,v.text,"Editor history   /   "..A.Safe(id).."   /   "..i,false)
        end
    end
end)
