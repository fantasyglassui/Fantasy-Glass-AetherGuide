-- A draft has no authority over a character, goal, binding or route.
-- The same transaction backs the display page and the recovery command.
local E=AetherGuide
local C,G,D=E.ConceptA,E.GlassFrame,E.RemasterStyle
local L=E.L
local function safe()
    return AetherGuideDB and AetherGuideCharDB and not E.saveBlocked and not E.FoundationRecovery.closed
        and not C.U.Fighting() and not E.publishingStep
end
local function db(scope)
    if scope=="character" then return AetherGuideCharDB end
    if scope=="account" then return AetherGuideDB end
end
local function canRead(root)
    return root and (root.companionDisplay==nil or D.Read(root))
end
local function valid(p)
    if not safe() or not p or p~=D.preview or p.owner~=AetherGuideCharDB or p.account~=AetherGuideDB then return false end
    return p.base==p.account.companionDisplay and p.localBase==p.owner.companionDisplay
end
function D:Refresh()
    E.Gamepad:Connect()
    G.Restyle()
    if C:IsShown() then C:Fit();C:Render() end
    if C.ReflowTracker then C:ReflowTracker() end
    if C.glassMenu and C.glassMenu:IsShown() then C:GlassTrackerMenuDraw() end
end
function D:Begin(scope,recover)
    local root=db(scope)
    if not safe() or not canRead(root) then return false end
    local current=D.Read(root)
    local copy=D.Copy(current and current.values)
    self.preview={owner=AetherGuideCharDB,account=AetherGuideDB,base=AetherGuideDB.companionDisplay,
        localBase=AetherGuideCharDB.companionDisplay,scope=scope,values=copy,previous=D.Copy(copy),revision=1}
    if recover then
        copy.theme,copy.text,copy.contrast,copy.plain,copy.art="Minimal",1.5,true,true,false
        self.preview.recovery=true
    end
    return true
end
function D:Edit(p,k,value)
    if not valid(p) or (value~=nil and not D.Valid(k,value)) then return false end
    local focused=C.focusRegion
    if k=="quiet" or k=="warnings" or k=="directions" then E.Speech:Stop() end
    p.values[k]=value
    p.revision=p.revision+1
    self:Refresh()
    if focused and not C.focusRegion then
        for _,entry in ipairs(C:FocusList()) do
            if entry.region==focused and not entry.edit then C:ShowFocus(entry);break end
        end
    end
    return true
end
function D:Cancel()
    if self.preview then self.preview=nil;self:Refresh() end
end
function D:Changes(p)
    local names={}
    for _,k in ipairs(self.fields) do
        if p.previous[k]~=p.values[k] then names[#names+1]=k end
    end
    return names
end
function D:Commit(p,rev,restore)
    if not valid(p) or rev~=p.revision then return false end
    local root=db(p.scope)
    local old=self.Read(root)
    if restore then
        if not old or type(old.previous)~="table" then return false end
        root.companionDisplay={version=1,values=self.Copy(old.previous)}
    else
        if #self:Changes(p)==0 then return false end
        root.companionDisplay={version=1,values=self.Copy(p.values),previous=self.Copy(p.previous)}
    end
    self.preview=nil
    self:Refresh()
    return true
end
function D:Open(recover)
    if not safe() then return end
    if self.preview and not recover and C.embedded=="@appearance" then return end
    if not C:IsShown() then C:Show() end
    if not self:Begin(recover and "character" or "account",recover) then
        E:Print(L["Display settings unavailable. Your previous values were kept."])
        return
    end
    C:OpenEmbedded("@appearance",L["Appearance and accessibility"])
    self:Refresh()
end
local function box(label,run,selected)
    return {label=label,run=run,selected=selected}
end
local function word(on) return on and L["On"] or L["Off"] end
local function leave()
    E.CompanionNav:Back()
end
local examples={
    {"Wait for your partner","Check the meeting point before accepting."},
    {"Return to Sentinel Hill","Finish gathering, then return to the chapter."},
    {"Compare equipment","Compare both roles before choosing a reward."},
    {"Check the cave entrance","Check the cave floor. Follow the written directions."}
}
C.CARD_PAGES["@appearance"]=function()
    local p=D.preview
    if not p then return {{title=L["Appearance and accessibility"],lines={"Display preview closed."}}} end
    local rev=p.revision
    local function when(fn)
        return function()
            if valid(p) and p.revision==rev then fn() end
        end
    end
    local function edit(k,x) return when(function() D:Edit(p,k,x) end) end
    local function scope(name)
        return when(function()
            if D:Begin(name) then D:Refresh() end
        end)
    end
    local current=D.Read(db(p.scope))
    local changes=D:Changes(p)
    local which=p.scope=="account" and L["Account"] or L["This character"]
    local lines,source={},{}
    for _,k in ipairs(D.fields) do
        local _,where=D:Value(k)
        if where=="character" then source[#source+1]=D:Field(k) end
    end
    for _,k in ipairs(changes) do
        lines[#lines+1]=D:Field(k).."   /   "..D:Describe(k,p.previous[k]).."  >  "..D:Describe(k,p.values[k])
    end
    if #changes==0 then lines[1]=L["Changes apply only after confirmation."] end
    if #source>0 then lines[#lines+1]=L["Character overrides"].."   /   "..table.concat(source,", ") end
    if p.scope=="account" then lines[#lines+1]=L["Character settings take priority."] end
    local top={title=which.."   /   "..L[D.names[D:Theme()]],kicker=L["Display preview"],lines=lines,
        actions={box(L["Cancel"],when(function() D:Cancel();leave() end))}}
    if #changes>0 then
        local apply=box(L["Apply"],when(function() if D:Commit(p,rev) then leave() end end))
        apply.primary=true
        table.insert(top.actions,1,apply)
    else
        local localScope=p.scope=="character"
        top.actions[#top.actions+1]=box(localScope and L["Edit account"] or L["Edit this character"],scope(localScope and "account" or "character"))
        if current and current.previous then
            top.actions[#top.actions+1]=box(L["Restore previous"],when(function() if D:Commit(p,rev,true) then leave() end end))
        end
    end
    local choices={}
    for _,key in ipairs({"Glass","Paper","Minimal"}) do
        local selected=D:Theme()==key
        choices[#choices+1]=box((selected and "+ " or "")..L[D.names[key]],edit("theme",key),selected)
    end
    local sizes={}
    for _,n in ipairs({.9,1,1.15,1.25,1.5}) do
        sizes[#sizes+1]=box(math.floor(100*n+.5).."%",edit("text",n),math.abs(D:Scale()-n)<.001)
    end
    local function toggle(k,label,on)
        return box(L[label].."   /   "..word(on),edit(k,not on),on)
    end
    local access={
        toggle("contrast","High contrast",D:Value("contrast")==true),
        toggle("plain","Plain type",D:Value("plain")==true),
        toggle("mono","Single ink",D:Value("mono")==true),
        toggle("art","Scenic art",D:Value("art")~=false),
        box(L["Tracker"].."   /   "..D:Describe("detail",D:Detail()),edit("detail",D:Detail()=="brief" and "full" or "brief")),
        box(L["Recovery preview"],when(function() D:Begin("character",true);D:Refresh() end))}
    local example=examples[p.case or 1]
    local sample={title=L[example[1]],kicker=L["Sample only"],lines={p.details and L[example[2]] or L["Review the warning first."]},actions={
        box(p.details and L["Hide details"] or L["Details"],when(function() p.details=not p.details;p.revision=rev+1;C:Render() end)),
        box(L["Next example"],when(function() p.case=(p.case or 1)%#examples+1;p.revision=rev+1;C:Render() end))}}
    if (p.case or 1)==1 then sample.lines[#sample.lines+1]={label="!   "..L["Warning"].."   /   "..L["Keep the escort on hold until both players agree."],tone="danger"} end
    local notes={L["Esc cancels the preview."].."   /   /ag display recovery"}
    for _,k in ipairs({"text","contrast","art"}) do
        if D:Overridden(k) then notes[#notes+1]=D:Field(k).."   /   "..(k=="art" and L["Off"] or L["A higher accessibility setting is active."]) end
    end
    if not G.OwnFont() then notes[#notes+1]=L["Game font"] end
    local view={top,{title=L["Appearance"],actions=choices},{title=L["Text size"].."   /   "..math.floor(D:Scale()*100+.5).."%",actions=sizes},
        {title=L["Reading preferences"],lines=notes,actions=access},sample}
    D:Controls(view,p,box,when,edit)
    local reset={}
    for _,k in ipairs(D.fields) do
        if p.values[k]~=nil then reset[#reset+1]=box(L["Inherit"].."   /   "..D:Field(k),edit(k,nil)) end
    end
    if #reset>0 then view[#view+1]={title=L["Use inherited values"],actions=reset} end
    return view
end
E:RegisterSlash("display",function(arg)
    if not safe() then E:Print(L["Open display preferences outside combat."]);return end
    D:Open(tostring(arg):lower():match("^%s*recovery%s*$")~=nil)
end,"preview themes and accessibility or use /ag display recovery")
