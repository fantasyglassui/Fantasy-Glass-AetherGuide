-- All three appearances share controls, bindings and focus order.
local E=AetherGuide
local D,C,G,L=E.RemasterStyle,E.ConceptA,E.GlassFrame,E.L
local P=E.Gamepad
function D:Target()
    return self:Value("large") and 44 or 32
end
function D:Glass()
    local key=self:Value("tint")
    if key then
        local t=E.GlassThemes:Find(key)
        if t then return {themeKey=t.key,bgColor=t.bg,borderColor=t.edge,bgAlpha=t.alpha} end
    end
    return AetherGuideDB and AetherGuideDB.glass
end
function D:Wash(owner)
    if not owner or not owner.CreateTexture then return end
    local wash=owner.displayTint
    local g=self:Skin()=="Glass" and not self:Value("mono") and self:Glass()
    local c=type(g)=="table" and g.bgColor
    if type(c)~="table" or type(c[1])~="number" or type(c[2])~="number" or type(c[3])~="number" then
        if wash then wash:Hide() end
        return
    end
    if not wash then
        wash=owner:CreateTexture(nil,"BACKGROUND",nil,6)
        owner.displayTint=wash
        wash:SetAllPoints(owner)
    end
    -- Keep text on the original opaque reading surface. Only the color
    -- overlay uses the user's opacity, and is capped for legibility.
    local alpha=math.min(1,math.max(0,tonumber(g.bgAlpha) or .8))
    wash:SetColorTexture(c[1],c[2],c[3],alpha*.20)
    wash:Show()
end
function D:Gamepad()
    local x=self:Value("pad")
    if x==nil then return P:On() end
    return x
end
-- Never bind keys. Only route an unassigned native button to the visible
-- window. ConsolePort owns its cursor and must not dispatch a second click.
local padKeys={{"PADDUP","Previous control"},{"PADDDOWN","Next control"},{"PADDLEFT","Previous control"},
    {"PADDRIGHT","Next control"},{"PAD1","Select"},{"PAD2","Back"},{"PAD3","Details"}}
local function free(key)
    if not GetBindingAction then return false end
    local ok,value=pcall(GetBindingAction,key,true)
    return ok and value==""
end
local function typing()
    return GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
end
function P:Handle(frame,key,menu)
    if not frame or not frame:IsShown() or C.U.Fighting() or typing() or E.saveBlocked or not D:Gamepad()
        or not frame.displayPad or not free(key) or self.cursorActive then return false end
    if menu and C.glassMenu~=frame or not menu and (frame~=C.frame or C.glassMenu and C.glassMenu:IsShown()) then return false end
    local delta=(key=="PADDUP" or key=="PADDLEFT") and -1 or (key=="PADDDOWN" or key=="PADDRIGHT") and 1
    if not delta and key~="PAD1" and key~="PAD2" and key~="PAD3" then return false end
    local held=E.CompanionNav.held
    if held[key] then return true end
    held[key]=true
    if menu then
        if delta then C:GlassTrackerMenuMove(delta)
        elseif key=="PAD3" then D:DescribeFocus(C.glassMenuFocus)
        else C:GlassTrackerMenuKey(key=="PAD1" and "ENTER" or "ESCAPE") end
    elseif delta then C:FocusMove(delta)
    elseif key=="PAD2" then C:Key("ESCAPE")
    elseif key=="PAD3" then D:DescribeFocus()
    elseif C.focusRegion then C:Key("ENTER")
    else E.CompanionNav:Focus() end
    return true
end
local function configure(frame,menu)
    if not frame or not frame.EnableGamePadButton or not frame.SetScript then return end
    local want=D:Gamepad() and not P.cursorActive and C_GamePad and C_GamePad.IsEnabled
    local ok,enabled=false,false
    if want then ok,enabled=pcall(want) end
    if not ok or not enabled then
        if frame.displayPad then pcall(frame.EnableGamePadButton,frame,false);frame.displayPad=nil end
        return
    end
    if not frame.displayHooks then
        local success=pcall(function()
            frame:SetScript("OnGamePadButtonDown",function(f,k) P:Handle(f,k,menu) end)
            frame:SetScript("OnGamePadButtonUp",function(_,k) E.CompanionNav.held[k]=nil end)
        end)
        if not success then return end
        frame.displayHooks=true
    end
    local active,result=pcall(frame.EnableGamePadButton,frame,true)
    frame.displayPad=active and result~=false
end
function P:Connect()
    if C.U.Fighting() then return end
    if ConsolePort and self.ControllerInUse() then self:RegisterCursorFrames() end
    self.cursorActive=ConsolePort and self.cursor==ConsolePort and self.registered and self.registered.AetherGuideGlassDashboard
    configure(C.frame,false)
    configure(C.glassMenu,true)
end
function P:Hints()
    if self.cursorActive then return {"ConsolePort   /   "..L["Controls"]} end
    local lines={}
    if C.frame and C.frame.displayPad then
        for _,r in ipairs(padKeys) do
            if free(r[1]) then lines[#lines+1]=r[1].."   /   "..L[r[2]] end
        end
    end
    if #lines==0 then lines[1]=L["Gamepad mode"].."   /   "..L["Unavailable"] end
    lines[#lines+1]="Tab   /   "..L["Next control"].."     Enter   /   "..L["Select"].."     Esc   /   "..L["Back"]
    return lines
end
E:RegisterCallback("SETTING_CHANGED",function(k) if k=="gamepadMode" then P:Connect() end end)
for _,event in ipairs({"PLAYER_REGEN_ENABLED","GAME_PAD_ACTIVE_CHANGED","GAME_PAD_CONNECTED","GAME_PAD_DISCONNECTED"}) do
    if event=="PLAYER_REGEN_ENABLED" or C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(event) then
        E:OnGameEvent(event,"DisplayControls",function()
            E.CompanionNav.held={}
            if C:IsShown() or C.glassMenu and C.glassMenu:IsShown() then P:Connect() end
        end)
    end
end

-- Temporary centering leaves the preferred anchor intact on the host.
function D:Center(restore)
    local t=C.tripTracker
    local host=E.trackerParts and E.trackerParts.frame
    if not t or not host or C.U.Fighting() or t.glassMoving then return false end
    t:ClearAllPoints()
    if restore then t:SetPoint("TOPLEFT",host,"TOPLEFT",0,0)
    else t:SetPoint("CENTER",UIParent,"CENTER",0,0) end
    t.displayCentered=not restore
    C:ReflowTracker()
    return true
end

-- Resolve text at render time. A locale switch must not change a stored ID.
local fields={theme="Appearance",text="Text size",contrast="High contrast",plain="Plain type",mono="Single ink",
    detail="Tracker",art="Scenic art",large="Large controls",pad="Gamepad mode",tint="Glass tint",
    warnings="Spoken warnings",directions="Spoken directions",quiet="Quiet mode"}
function D:Field(k) return L[fields[k] or k] end
function D:Describe(k,value)
    if value==nil then return L["Inherit"] end
    if k=="theme" then return L[self.names[value]] end
    if k=="text" then return math.floor(value*100+.5).."%" end
    if k=="detail" then return L[value=="full" and "Full instructions" or "Short instructions"] end
    if k=="tint" then return E.GlassThemes:Find(value).name end
    return value and L["On"] or L["Off"]
end
function D:Overridden(k)
    if k=="contrast" then return E.Access:HighContrast() and not self:Value(k) end
    if k=="text" then return self:Value(k) and self:Scale()>self:Value(k) end
    if k=="art" then return self:Value(k)~=false and not self:Art() end
    return false
end
function D:Controls(view,p,box,when,edit)
    local function toggle(k,on)
        return box(self:Field(k).."   /   "..self:Describe(k,on),edit(k,not on),on)
    end
    local focus={title=L["More controls"],lines=P:Hints(),actions={
        toggle("large",self:Value("large")==true),toggle("pad",self:Gamepad()),
        box(C.tripTracker and C.tripTracker.displayCentered and L["Return to saved position"] or L["Center tracker"],
            when(function() self:Center(C.tripTracker and C.tripTracker.displayCentered);C:Render() end))}}
    local host=E.trackerParts and E.trackerParts.frame
    if host and not host:IsShown() and E.ToggleTracker and not (E.ArrowWindow and E.ArrowWindow:ArrowOnly()) then
        focus.actions[#focus.actions+1]=box(L["Show tracker"],when(function()
            if not host:IsShown() then E.ToggleTracker();C:Render() end
        end))
    end
    view[#view+1]=focus
    local function listen(k,label)
        return box(L[label],when(function() self:Read(k) end))
    end
    local speech={title=L["Read current step"],actions={
        listen("step","Read current step"),listen("warning","Repeat warning"),
        box(L["Stop speech"],when(function() E.Speech:Stop() end)),
        toggle("warnings",self:Value("warnings")~=false),toggle("directions",self:Value("directions")~=false),
        toggle("quiet",self:Value("quiet")==true)},lines={"/ag speak on   /   /ag speak off   /   /ag speak focus"}}
    speech.lines[#speech.lines+1]=L["Read focused control"].."   /   /ag speak focus"
    if not E.Speech:Supported() then speech.lines[#speech.lines+1]=L["Unavailable"] end
    view[#view+1]=speech
    if self:Theme()=="Glass" then
        local glass=self:Glass()
        local selected=type(glass)=="table" and glass.themeKey
        local tints={title=L["Glass tint"],actions={box(L["Saved tint"],edit("tint",nil))}}
        if not selected and type(glass)=="table" and glass.bgColor then tints.lines={L["Custom tint"]} end
        for _,t in ipairs(E.GlassThemes.list) do
            local picked=selected==t.key
            tints.actions[#tints.actions+1]=box((picked and "+ " or "")..L[t.name],edit("tint",t.key),picked)
        end
        view[#view+1]=tints
    end
    local keys={title=L["Preview shortcuts"],lines={},actions={}}
    for _,name in ipairs({"left","right"}) do
        local side=name
        keys.actions[#keys.actions+1]=box(side=="left" and L["Left hand"] or L["Right hand"],when(function()
            p.keys=side;p.revision=p.revision+1;C:Render()
        end))
    end
    if p.keys then
        local rows=E.Keys:Preview(p.keys)
        if rows then
            for _,r in ipairs(rows) do
                local status=not r.before and L["Unavailable"] or r.state=="busy" and L["Assigned elsewhere"].."   /   "..(_G["BINDING_NAME_"..r.before] or r.before)
                    or r.state=="personal" and L["Already assigned"] or L["Free"]
                local label=_G["BINDING_NAME_"..r.command] or r.command
                keys.lines[#keys.lines+1]=r.key.."   /   "..label.."   /   "..status
            end
            -- Explicit binding commands remain separate from display Apply.
            keys.lines[#keys.lines+1]="/ag keys "..p.keys.."    /    /ag keys clear"
        else keys.lines[1]=L["Unavailable"] end
    end
    view[#view+1]=keys
end
