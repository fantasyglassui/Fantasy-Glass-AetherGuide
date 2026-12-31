-- Keep a short path of view identifiers and reading positions. Never
-- retain row closures, quest state, confirmations or typed private text.
local E=AetherGuide
local C,G,D=E.ConceptA,E.GlassFrame,E.RemasterStyle
local L=E.L
local N={trail={},held={}}
E.CompanionNav=N
function N:CancelPreview()
    if D.preview then D.preview=nil;E.Gamepad:Connect();G.Restyle();C:Fit();C:ReflowTracker() end
end
function N:Clear()
    self:CancelPreview()
    self.trail={}
end
function N:Remember(key)
    if not C:IsShown() or key==C.embedded then return end
    if C.embedded=="@appearance" then self:CancelPreview();return end
    local a=self.trail
    if #a>0 and a[#a].view==key then table.remove(a);return end
    a[#a+1]={tab=C.tab,view=C.embedded,title=C.embedTitle,page=C.embedPage,
        offset=C.scroll and C.scroll:GetVerticalScroll() or 0,focus=C.focusLabel}
    if #a>12 then table.remove(a,1) end
    if C.focusRegion then C:ShowFocus(nil) end
end
function N:Focus(label)
    local list=C:FocusList()
    local fallback
    for _,item in ipairs(list) do
        if label and label==item.label and not item.edit then C:ShowFocus(item);return end
        if item.page==C.tab then fallback=item end
    end
    C:ShowFocus(fallback or list[1])
end
function N:Back()
    if C.U.Fighting() then return end
    if not C.embedded then C:SetTab("tools");return end
    self:CancelPreview()
    local prev=table.remove(self.trail)
    if not prev then C:CloseEmbedded();return end
    C.tab=prev.tab
    C.embedded,C.embedTitle,C.embedPage,C.embedRows=prev.view,prev.title,prev.page,nil
    C.pageStatus=nil
    C:ShowFocus(nil)
    C:Render()
    if C.scroll then C.scroll:SetVerticalScroll(math.min(prev.offset,C.scroll:GetVerticalScrollRange() or 0)) end
    if prev.focus then self:Focus(prev.focus) end
end
function N:KeyDown(frame,key,handler)
    if C.U.Fighting() then return end
    local input=GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    local used=false
    if not input then
        if self.held[key] then used=true
        else
            used=handler(C,key)
            if used and frame:IsShown() and (key=="ENTER" or key=="SPACE" or key=="ESCAPE") then self.held[key]=true end
        end
    end
    if frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(not used) end
end
function N:Keys(frame,method)
    frame:SetScript("OnKeyDown",function(f,k) N:KeyDown(f,k,C[method]) end)
    frame:SetScript("OnKeyUp",function(f,k)
        N.held[k]=nil
        if f.SetPropagateKeyboardInput and not C.U.Fighting() then f:SetPropagateKeyboardInput(true) end
    end)
end
E:OnGameEvent("PLAYER_REGEN_DISABLED","RemasterControls",function()
    N.held={}
    if C:IsShown() then C:ShowFocus(nil) end
end)
function N:Tab()
    local key=C.embedded
    if key=="townRecipes" or key=="townSource" or key=="townJournal" then return "atlas" end
    if key=="tripAtlas" or key=="tripWorld" or key=="navigation" or key=="@travelitinerary" then return "atlas" end
    if key=="shelf" or key=="shelfReview" or key=="profiles" or key=="audit" then return "guides" end
    if key=="journey" or key=="trip" or key=="plans" or key=="planWeek" then return "home" end
    if C.tab=="guides" or C.tab=="atlas" or C.tab=="home" then return C.tab end
    return "tools"
end
local function page(name,key)
    return {label=name,run=function() C:OpenEmbedded(key,name) end}
end
function N:Atlas()
    local step,i,g=C:Active()
    local top={title=L["Atlas"],key="atlas",glassHero=true,lines={g and g.title or L["No active guide selected."]}}
    local here={title="Route and travel",lines={},actions={page("Check navigation","navigation"),
        page(L["Travel itinerary"],"@travelitinerary"),page("Return to Journey","journey")}}
    if g and step then
        local arrival,bearing=C:TravelContext(step)
        here.lines[1]=bearing or C.GlassDescribe(step)
        here.lines[2]=arrival or "Check your position before traveling."
        local path=C:RoutePoints(g,i,step)
        if path and path.points and #path.points>0 and not AetherGuideCharDB.connectedTrip then here.map=path end
    end
    if AetherGuideCharDB.connectedTrip then
        here.lines={"Chapter paused. Check the active trip before choosing another destination."}
        here.actions[1]=page("Current trip","trip")
    end
    local explore={title="Explore the world",actions={page("Collections and visits","tripAtlas"),
        page("World discovery","tripWorld"),page("Reputation targets","tripStanding")}}
    local planner={title="Town planner",lines={"Plan stops around the current chapter."},
        actions={page("Find a recipe","townRecipes"),page("Review stops","tripTown"),page("Zone journal","townJournal")}}
    return {top,here,explore,planner}
end
function N:Home(g,i,s)
    local cards=C:GlassToday(g,i,s)
    if cards[1] then
        cards[1].inspect=page("Journey details","journey")
        if AetherGuideCharDB and AetherGuideCharDB.connectedTrip and E.TrackerFocus then
            return E.TrackerFocus:Dashboard(cards,g,i,s)
        end
    end
    return cards
end
function N:Header(panel,layout)
    local pad=C.GLASS_PAD
    local w=panel:GetWidth()
    local tabH=math.max(D:Target(),G.Grow(36))
    local size=math.max(D:Target(),G.Grow(32))
    local centered=13+math.floor((tabH-size)/2)
    local current=self:Tab()
    local brand=panel.brand
    G.SetFont(brand,19,"heading")
    local emblem=D:Art()
    local x=pad+(emblem and 32 or 0)
    brand:ClearAllPoints()
    brand:SetPoint("LEFT",panel,"TOPLEFT",x,-(13+math.floor(tabH/2)))
    if not panel.gem then
        panel.gem=panel:CreateTexture(nil,"ARTWORK")
        panel.gem:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\JourneyGem")
    end
    G.Place(panel.gem,panel,pad,13+(tabH-28)/2,26,28)
    panel.gem:SetShown(emblem)
    local brandW=G.Grow(136)
    brand:SetWidth(brandW)
    brand:SetWordWrap(false)
    local start=x+brandW+12
    G.Place(panel.close,panel,w-pad-size,centered,size,size)
    G.Place(panel.help,panel,w-pad-2*size-8,centered,size,size)
    local right=w-pad-2*size-16
    local display=panel.appearance
    G.Style(display,L["Appearance"],function() D:Open() end,C.embedded=="@appearance" and "plainSelected" or "button")
    local dw=math.max(G.Grow(110),C.LabelNeed(display.label))
    right=right-dw
    G.Place(display,panel,right,centered,dw,size)
    G.FitLabel(display)
    local widths,total={},0
    for i,t in ipairs(C.headerTabs) do
        local key=t[1]
        local b=panel.tabs[key]
        G.Style(b,t[2],function() C:SetTab(key) end,current==key and "plainSelected" or "plain")
        G.SetFont(b.label,15,"bold")
        local needed=math.max(G.Grow(68),C.LabelNeed(b.label)+6)
        widths[i]=needed
        total=total+needed+8
    end
    local second=right-start-total<G.Grow(146)
    local y=second and (tabH+22) or 13
    local left=second and pad or start
    local free=math.floor((w-2*pad-24)/4)
    for i,t in ipairs(C.headerTabs) do
        local width=second and free or widths[i]
        local b=panel.tabs[t[1]]
        G.Place(b,panel,left,y,width,tabH)
        G.FitLabel(b)
        left=left+width+8
    end
    local sx=second and start or left+6
    local searchW=math.max(48,right-sx-10)
    G.Place(panel.search,panel,sx,centered,searchW,size)
    if searchW< G.Grow(235) then panel.searchHint:SetText(L["Search"]) end
    D:Ink(panel.search);D:Ink(panel.input)
    D:Chrome(panel,"top")
    local bottom=y+tabH+13
    layout.header={search=true,close=true,help=true,searchRow=1,rows=second and 2 or 1,
        tabs={L["Journey"],L["Guides"],L["Atlas"],L["Tools"]},active=current,skin=D:Skin(),height=bottom}
    return bottom
end
