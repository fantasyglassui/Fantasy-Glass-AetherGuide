-- AetherGuide/UI.lua
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L

-- An on/off word for setting buttons, in the player's language.
local function OnOff(on)
    return on and (AetherGuide:ThemeText("|cff66ff99") .. L["ON"] .. "|r") or (AetherGuide:ThemeText("|cffff5555") .. L["OFF"] .. "|r")
end

local filterNearLevel = false
local searchQuery = ""
local exportMode = "STRING" -- "STRING" or "LUA"

local THEME_PRESETS = {
    { name = "Aether Cyan",     r = 0.45, g = 0.82, b = 1.00, a = 0.60 },
    { name = "Arcane Violet",   r = 0.72, g = 0.48, b = 1.00, a = 0.62 },
    { name = "Astral Gold",     r = 1.00, g = 0.82, b = 0.38, a = 0.60 },
    { name = "Emerald Crystal", r = 0.36, g = 0.92, b = 0.65, a = 0.60 },
    { name = "Frost White",     r = 0.88, g = 0.94, b = 1.00, a = 0.55 },
}

local LAYOUT_PROFILES = {
    {
        name = "Minimalist Glass",
        bgAlpha = 0.42,
        scale = 0.95,
        compact = true,
        borderColor = { 0.45, 0.82, 1.00, 0.45 },
    },
    {
        name = "Full Quest HUD",
        bgAlpha = 0.66,
        scale = 1.00,
        compact = false,
        borderColor = { 0.45, 0.82, 1.00, 0.60 },
    },
    {
        name = "High-Contrast Glass",
        bgAlpha = 0.88,
        scale = 1.05,
        compact = false,
        borderColor = { 1.00, 0.82, 0.38, 0.85 },
    },
}

local GetGlassConfig = Engine.GetGlassConfig
local ApplyGlassStyle = Engine.ApplyGlassStyle
local CreateGlassButton = Engine.CreateGlassButton

-- Plain slider built by hand, so it doesn't depend on Blizzard templates that
-- differ between WoW clients.
local function CreateGlassSlider(parent, name)
    local s = CreateFrame("Slider", name, parent, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(16)
    s:EnableMouse(true)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    Engine:Tint(s, "SetBackdropColor", "background", 0.8)
    Engine:Tint(s, "SetBackdropBorderColor", "border", 0.45)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 18)
    Engine:Tint(thumb, "SetColorTexture", "border", 0.9)
    s:SetThumbTexture(thumb)
    s.Low = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.Low:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -2)
    s.High = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.High:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", 0, -2)
    s.Text = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    s.Text:SetPoint("BOTTOM", s, "TOP", 0, 2)
    return s
end

local frame = CreateFrame("Frame", "AetherGuideTrackerFrame", UIParent, "BackdropTemplate")
-- The arrow is its own window (ArrowWindow.lua).
local AW = Engine.ArrowWindow
frame:SetSize(392, 178)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetClampedToScreen(true)
ApplyGlassStyle(frame)
Engine.RoundGlass(frame, 12)
-- The pill sits above the card, so keep it on screen too.
if frame.SetClampRectInsets then frame:SetClampRectInsets(0, 0, 46, 0) end
-- Default spot until saved settings load, so the tracker can always be seen.
frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -180)

local topSheen = frame:CreateTexture(nil, "ARTWORK")
topSheen:SetPoint("TOPLEFT", 1, -1)
topSheen:SetPoint("TOPRIGHT", -1, -1)
topSheen:SetHeight(32)
Engine:Tint(topSheen, "SetColorTexture", "highlight", 0.10)
topSheen:Hide() -- 3.6.3: the rounded card has no square sheen

frame:SetScript("OnDragStart", function(self)
    if AetherGuideDB and AetherGuideDB.locked then
        return
    end
    if not InCombatLockdown() then
        self:StartMoving()
    end
end)

frame:HookScript("OnShow", function()
    if AW.ArrowOnly and AW:ArrowOnly() then frame:Hide() return end
    AW:Sync()
end)
frame:HookScript("OnHide", function() AW:Sync() end)

frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if Engine.SnapFrame then Engine.SnapFrame(self) end
    if AetherGuideDB then
        local point, _, relPoint, xOfs, yOfs = self:GetPoint(1)
        AetherGuideDB.point = { point, "UIParent", relPoint, xOfs, yOfs }
    end
end)

local StylePrimary, chips, headerBand, headerLine, RefreshChips = Engine.StylePrimary -- the rest are set further down
local navBox, arrowTex, distText = AW.frame, AW.arrow, AW.dist

local OpenSettingsDialog -- forward declared so configBtn calls latest wrapper

-- Icon buttons on the tracker: a texture instead of a cryptic character.
local function ButtonIcon(btn, path, inset)
    btn:SetText("")
    local icon = btn:CreateTexture(nil, "ARTWORK")
    inset = inset or 4
    icon:SetPoint("TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", -inset, inset)
    icon:SetTexture(path)
    btn.icon = icon
    return icon
end

-- 3.6.3: the step sits in a rounded pill above the card, with the buttons you
-- use most. Drag it to move the tracker.
local pill = CreateFrame("Frame", "AetherGuideTrackerPill", frame, "BackdropTemplate")
pill:SetHeight(40)
pill:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, 6)
pill:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, 6)
pill:EnableMouse(true)
pill:RegisterForDrag("LeftButton")
pill:SetScript("OnDragStart", function() local fn = frame:GetScript("OnDragStart"); if fn then fn(frame) end end)
pill:SetScript("OnDragStop", function() local fn = frame:GetScript("OnDragStop"); if fn then fn(frame) end end)
ApplyGlassStyle(pill)
Engine.RoundGlass(pill, "pill")
Engine.TrackerPill = pill
do
    -- The quest mark: ! to pick up, ? to hand in. Click it for a map waypoint.
    local mark = CreateFrame("Button", nil, pill, "BackdropTemplate")
    mark:SetSize(30, 30)
    mark:SetPoint("LEFT", pill, "LEFT", 5, 0)
    Engine.RoundGlass(mark, "pill", true)
    mark:SetBackdropColor(0.23, 0.165, 0.05, 1)
    local glyph = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    glyph:SetPoint("CENTER", 0, 0)
    glyph:SetText("!")
    mark.glyph = glyph
    mark:SetScript("OnClick", function() Engine:SetWaypoint(Engine:GetActiveStep(), true) end)
    mark:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Click to put a waypoint on the map for this step."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    mark:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pill.mark = mark
    local title = pill:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", mark, "TOPRIGHT", 8, -1)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    pill.title = title
end

local configBtn = CreateGlassButton(pill, 24, 24, "")
Engine.RoundGlass(configBtn, "pill", true)
ButtonIcon(configBtn, "Interface\\Icons\\INV_Misc_Gear_01", 5):SetTexCoord(0.15, 0.85, 0.15, 0.85)
configBtn:SetScript("OnClick", function()
    -- 4.0: the dashboard takes the click unless the player wants the old way (Dashboard.lua).
    if Engine.OnGearClick and Engine.OnGearClick() then return end
    if OpenSettingsDialog then OpenSettingsDialog() end
end)
configBtn:SetScript("OnEnter", function(self)
    local title, line = L["Settings"], L["Look, map and arrow, quests, gear, party and more."]
    if Engine.GearTooltip then title, line = Engine.GearTooltip() end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(title)
    GameTooltip:AddLine(line, 1, 1, 1, true)
    GameTooltip:Show()
end)
configBtn:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

local compactBtn = CreateGlassButton(pill, 24, 24, "")
Engine.RoundGlass(compactBtn, "pill", true)
ButtonIcon(compactBtn, Engine.Icons.Path("collapse"), 4)
compactBtn:SetPoint("RIGHT", configBtn, "LEFT", -4, 0)
pill.title:SetPoint("RIGHT", compactBtn, "LEFT", -6, 0)

local selectorBtn = CreateFrame("Button", nil, frame, "BackdropTemplate")
selectorBtn:SetHeight(22)
selectorBtn:SetPoint("TOPLEFT", 10, -8)
ApplyGlassStyle(selectorBtn, 0, 0, 0, 0, 0)

do
local selectorHighlight = selectorBtn:CreateTexture(nil, "HIGHLIGHT")
selectorHighlight:SetAllPoints()
Engine:Tint(selectorHighlight, "SetColorTexture", "highlight", 0.08)
end

local selectorText = selectorBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
selectorText:SetPoint("LEFT", 8, 0)
selectorText:SetPoint("RIGHT", -22, 0)
selectorText:SetJustifyH("LEFT")
selectorText:SetWordWrap(false)
selectorText:SetText(L["Select a Guide..."])

local arrowText = selectorBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
arrowText:SetPoint("RIGHT", -7, 0)
arrowText:SetText("v")

-- The header: a darker band behind the guide name, edged in the theme's color,
-- and the name in the game's quest-title lettering.
headerBand, headerLine = Engine.AddHeaderBand(frame, 36)
headerBand:Hide(); headerLine:Hide() -- 3.6.3: no square band in the rounded card

-- "34 of 212", across from the guide's name.
Engine.trackerCount = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
Engine.trackerCount:SetPoint("RIGHT", frame, "TOPRIGHT", -12, -19)
Engine.trackerCount:SetJustifyH("RIGHT")

-- Time left in this guide at your pace ("about 2 h to 30"), in the header.
do
    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetPoint("RIGHT", Engine.trackerCount, "LEFT", -8, 0)
    fs:SetJustifyH("RIGHT")
    selectorBtn:SetPoint("RIGHT", fs, "LEFT", -4, 0)
    function Engine:RefreshTimeLeft()
        local text = ""
        local guide = self:GetActiveGuide()
        local target = guide and tonumber(guide.maxLevel)
        if self:GetSetting("trackerTimeLeft") ~= false and target and self.Pace and not (AetherGuideDB and AetherGuideDB.compact) then
            text = self.Pace:TimeToLevelText(target) or ""
        end
        fs:SetText(text)
        fs:SetWidth(text ~= "" and math.min(140, (fs:GetStringWidth() or 0) + 2) or 1)
    end
    Engine:RegisterSetting({
        key = "trackerTimeLeft", section = "display", default = true,
        label = "Time left in the guide",
        tooltip = "How long the rest of this guide should take at your pace so far, in the tracker's header.",
        onChange = function() Engine:RefreshTimeLeft() end,
    })
end
Engine:StyleTitle(selectorText, 13)

local progressBg = frame:CreateTexture(nil, "ARTWORK")
progressBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -32)
progressBg:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -32)
progressBg:SetHeight(4)
progressBg:SetColorTexture(0, 0, 0, 0.5)

local progressFill = frame:CreateTexture(nil, "OVERLAY")
progressFill:SetPoint("TOPLEFT", progressBg, "TOPLEFT", 0, 0)
progressFill:SetHeight(4)
progressFill:SetWidth(1)
Engine:Tint(progressFill, "SetColorTexture", "navigation", 0.90)

-- Dropdown Menu with Level Filter & Search
local menuFrame = CreateFrame("Frame", "AetherGuideMenu", frame, "BackdropTemplate")
menuFrame:SetPoint("TOPLEFT", selectorBtn, "BOTTOMLEFT", 0, -5)
menuFrame:SetWidth(276)
menuFrame:SetHeight(272)
menuFrame:SetFrameStrata("DIALOG")
ApplyGlassStyle(menuFrame, 0.90)
menuFrame:Hide()

local levelFilterBtn = CreateGlassButton(menuFrame, 260, 20, L["Level Filter: Off (All Levels)"])
levelFilterBtn:SetPoint("TOPLEFT", 8, -8)

local searchBox = CreateFrame("EditBox", nil, menuFrame, "InputBoxTemplate")
searchBox:SetSize(254, 20)
searchBox:SetPoint("TOPLEFT", 12, -32)
searchBox:SetAutoFocus(false)
searchBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
end)

local menuRows = {}

local function MatchesPlayerLevel(guide)
    if not filterNearLevel then return true end
    local playerLvl = UnitLevel and UnitLevel("player")
    if not playerLvl or playerLvl <= 0 then return true end
    local minLvl = (guide.minLevel or 1) - 2
    local maxLvl = (guide.maxLevel or 60) + 3
    return playerLvl >= minLvl and playerLvl <= maxLvl
end

local function MatchesSearchQuery(guide)
    if not searchQuery or searchQuery == "" then return true end
    -- GuideMenuSearch.lua: every word, levels ("20") and factions too.
    if Engine.GuideMenu then return Engine.GuideMenu.Matches(guide, searchQuery) end
    local q = searchQuery:lower()
    local title = (guide.title or ""):lower()
    local cat = (guide.category or ""):lower()
    return title:find(q, 1, true) ~= nil or cat:find(q, 1, true) ~= nil
end

local function SyncLevelFilterButtonLabel()
    local playerLvl = UnitLevel and UnitLevel("player") or 1
    if filterNearLevel then
        levelFilterBtn:SetText(L["Level Filter: Near Lv %d"]:format(playerLvl))
    else
        levelFilterBtn:SetText(L["Level Filter: Off (All Levels)"])
    end
end

local function GetGroupedGuides()
    local playerFaction = UnitFactionGroup("player")
    local allGuides = {}
    for id,g in pairs(Engine:GetUnloadedGuides()) do allGuides[id]=g end
    for id,g in pairs(Engine:GetAllGuides()) do allGuides[id]=g end
    local buckets = {}
    local categories = {}

    for _, guide in pairs(allGuides) do
        local gFaction = guide.faction or "Both"
        if (not guide.experimental or Engine:GetSetting("experimentalRoutes")) and (gFaction == "Both" or gFaction == playerFaction or (Engine.GuideMenu and Engine.GuideMenu:AllFactions()))
            and MatchesPlayerLevel(guide)
            and MatchesSearchQuery(guide) then
            local cat = guide.category or "General"
            if not buckets[cat] then
                buckets[cat] = {}
                table.insert(categories, cat)
            end
            table.insert(buckets[cat], guide)
        end
    end

    table.sort(categories)
    for _, cat in ipairs(categories) do
        table.sort(buckets[cat], function(a, b)
            local minA, minB = a.minLevel or 0, b.minLevel or 0
            if minA ~= minB then return minA < minB end
            if a.title ~= b.title then return (a.title or "") < (b.title or "") end
            return a.id < b.id
        end)
    end

    return categories, buckets
end

local scrollFrame = CreateFrame("ScrollFrame", "AetherGuideScroll", menuFrame, "UIPanelScrollFrameTemplate")
scrollFrame:SetPoint("TOPLEFT", 6, -56)
scrollFrame:SetPoint("BOTTOMRIGHT", -26, 6)

local scrollChild = CreateFrame("Frame", nil, scrollFrame)
scrollChild:SetWidth(240)
scrollChild:SetHeight(1)
scrollFrame:SetScrollChild(scrollChild)

local function AcquireMenuRow(index)
    if menuRows[index] then return menuRows[index] end
    local row = CreateFrame("Button", nil, scrollChild)
    row:SetHeight(20)
    row:SetPoint("LEFT", 0, 0)
    row:SetPoint("RIGHT", 0, 0)

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    Engine:Tint(highlight, "SetColorTexture", "highlight", 0.25)
    row.highlight = highlight

    local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", 4, 0)
    label:SetPoint("RIGHT", -4, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    row.label = label
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    menuRows[index] = row
    return row
end

local menuItems={}
local function RenderMenuRows()
    local offset=math.max(0,scrollFrame:GetVerticalScroll() or 0)
    local first=math.floor(offset/20)+1
    local h=scrollFrame:GetHeight() or 0
    if h<=0 then h=272 end -- not laid out yet: the menu's tallest size
    local count=math.ceil(h/20)+2
    for slot=1,count do
        local row=AcquireMenuRow(slot)
        local i=first+slot-1; local item=menuItems[i]
        if item then
            row:ClearAllPoints(); row:SetPoint("TOPLEFT",0,-(i-1)*20); row:SetPoint("TOPRIGHT",0,-(i-1)*20)
            row.label:SetText(item.text)
            if item.click then row:Enable(); row.highlight:Show() else row:Disable(); row.highlight:Hide() end
            row:SetScript("OnClick",item.click); row:Show()
        else row:SetScript("OnClick",nil); row:Hide() end
    end
    for i=count+1,#menuRows do menuRows[i]:Hide() end
end
local RebuildGuideMenu
RebuildGuideMenu=function()
    SyncLevelFilterButtonLabel()
    menuItems={}
    local categories,buckets=GetGroupedGuides()
    local active=Engine:GetActiveGuide()
    local function add(text,click) menuItems[#menuItems+1]={text=text,click=click} end
    -- Campaign route families not loaded yet ("load the campaign only when
    -- needed"): a row each under the campaign's category (CampaignLoader.lua).
    local familyRows,campaignCat={},nil
    if Engine.GetCampaignFamilies then
        local q=(searchQuery or ""):lower()
        for _,f in ipairs(Engine:GetCampaignFamilies()) do
            -- With the campaign's guide titles each guide has its own row instead.
            local listed=type(Engine.CampaignCatalog.guides)=="table"
            if not f.loaded and not listed and (q=="" or f.name:lower():find(q,1,true)) then familyRows[#familyRows+1]=f end
        end
        if #familyRows>0 then
            campaignCat=Engine:CampaignMenuCategory()
            if not buckets[campaignCat] then
                buckets[campaignCat]={}
                table.insert(categories,campaignCat)
                table.sort(categories)
            end
        end
    end
    -- A guide row: left-click picks it, right-click stars it (GuideLists.lua).
    local GL=Engine.GuideLists
    local function guideRow(g)
        local prefix=active and active.id==g.id and ("|cff"..Engine:EdgeHex().."> |r") or "   "
        local star=GL and GL:IsFavorite(g.id) and AetherGuide:ThemeText("|cffffd966*|r ") or ""
        local tag=g.minLevel and g.maxLevel and (AetherGuide:ThemeText(" |cff8899aa[%d-%d]|r")):format(g.minLevel,g.maxLevel) or ""
        if Engine.GuideMenu then tag=tag..Engine.GuideMenu.FactionTag(g) end
        add(prefix..star..g.title..tag..(g.unloaded and " [load]" or ""),function(_,button)
            if button=="RightButton" and GL then GL:ToggleFavorite(g.id); RebuildGuideMenu(); return end
            if Engine:SelectGuide(g.id) then menuFrame:Hide() elseif Engine.Recovery then Engine.Recovery:GuideFailed(g.id) else print("AetherGuide: guide could not be loaded.") end
        end)
    end
    if GL and (searchQuery or "")=="" then
        local fav,recent=GL:Top()
        if #fav>0 then
            add("|cff"..Engine:EdgeHex()..L["Favorites"].."|r")
            for _,g in ipairs(fav) do guideRow(g) end
        end
        if #recent>0 then
            add("|cff"..Engine:EdgeHex()..L["Recently used"].."|r")
            for _,g in ipairs(recent) do guideRow(g) end
        end
    end
    for _,cat in ipairs(categories) do
        add("|cff"..Engine:EdgeHex()..cat.."|r")
        for _,guide in ipairs(buckets[cat]) do guideRow(guide) end
        if cat==campaignCat then
            for _,f in ipairs(familyRows) do
                local family=f.family
                add("   |cff8899aa"..(L["%s: not loaded, click to load"]):format(f.name).."|r",function()
                    Engine:LoadCampaignFamilyByHand(family)
                    RebuildGuideMenu()
                end)
            end
        end
    end
    if #menuItems==0 then add(AetherGuide:ThemeText("|cff8899aa")..L["No matching guides found"].."|r") end
    local height=#menuItems*20
    scrollChild:SetHeight(math.max(20,height)); menuFrame:SetHeight(math.min(272,height+66))
    scrollFrame:SetVerticalScroll(0); RenderMenuRows()
end
scrollFrame:HookScript("OnVerticalScroll",RenderMenuRows)
scrollFrame:HookScript("OnSizeChanged",RenderMenuRows)

searchBox:SetScript("OnTextChanged", function(self)
    searchQuery = self:GetText() or ""
    if not menuFrame:IsShown() then return end
    -- Typing quickly rebuilds once, when you pause (GuideMenuSearch.lua).
    if Engine.GuideMenu then Engine.GuideMenu:Later(RebuildGuideMenu) else RebuildGuideMenu() end
end)
Engine.guideMenuLevelButton = levelFilterBtn
Engine.RebuildGuideMenu = function() RebuildGuideMenu() end

levelFilterBtn:SetScript("OnClick", function()
    filterNearLevel = not filterNearLevel
    RebuildGuideMenu()
end)

selectorBtn:SetScript("OnClick", function()
    if menuFrame:IsShown() then
        menuFrame:Hide()
    else
        RebuildGuideMenu()
        menuFrame:Show()
    end
end)
function Engine:OpenGuideMenu()
    if _G.AetherGuideTrackerFrame then _G.AetherGuideTrackerFrame:Show() end
    RebuildGuideMenu()
    menuFrame:Show()
end

local dismissFrame = CreateFrame("Frame", nil, UIParent)
dismissFrame:SetAllPoints(UIParent)
dismissFrame:SetFrameStrata("MEDIUM")
dismissFrame:EnableMouse(true)
dismissFrame:SetScript("OnMouseDown", function()
    if menuFrame:IsShown() then menuFrame:Hide() end
end)
dismissFrame:Hide()

menuFrame:HookScript("OnShow", function() dismissFrame:Show() end)
menuFrame:HookScript("OnHide", function() dismissFrame:Hide() end)

-- Step Action, Notes & Live Quest Objective Progress
local actionText = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
actionText:SetPoint("TOPLEFT", pill.title, "BOTTOMLEFT", 0, -2)
actionText:SetPoint("RIGHT", pill.title, "RIGHT", 0, 0)
actionText:SetJustifyH("LEFT")
actionText:SetWordWrap(false)

local noteText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
noteText:SetPoint("TOPLEFT", progressBg, "BOTTOMLEFT", 0, -8)
noteText:SetPoint("TOPRIGHT", progressBg, "BOTTOMRIGHT", 0, -8)
noteText:SetJustifyH("LEFT")
noteText:SetWordWrap(true)
Engine:Tint(noteText, "SetTextColor", "noteText")

local objectiveText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
objectiveText:SetPoint("TOPLEFT", noteText, "BOTTOMLEFT", 0, -5)
objectiveText:SetPoint("TOPRIGHT", noteText, "BOTTOMRIGHT", 0, -5)
objectiveText:SetJustifyH("LEFT")
objectiveText:SetWordWrap(true)

local utilityBadge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
utilityBadge:SetHeight(18)
utilityBadge:SetPoint("BOTTOMLEFT", 10, 38)
utilityBadge:SetPoint("BOTTOMRIGHT", -10, 38)
ApplyGlassStyle(utilityBadge, 0.65, 1.0, 0.82, 0.38, 0.65)
Engine.RoundGlass(utilityBadge, 6)
utilityBadge:Hide()

local utilityText = utilityBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
utilityText:SetPoint("LEFT", 6, 0)
utilityText:SetPoint("RIGHT", -6, 0)
utilityText:SetJustifyH("LEFT")
utilityText:SetWordWrap(false)

Engine:RegisterSetting({
    key = "smoothArrow", section = "map", default = true,
    label = "Smooth arrow",
    tooltip = "The arrow turns smoothly and holds still in the last few yards instead of jittering.",
})
Engine:RegisterSetting({
    key = "hideFinishedObjectives", section = "display", default = false,
    label = "Hide finished objectives",
    tooltip = "Finished quest objectives drop off the tracker, so only what's left shows.",
    onChange = function() if Engine.RefreshObjectives then Engine.RefreshObjectives() end end,
})
local function BuildObjectiveSummary(step)
    if not step or step.action ~= "COMPLETE" or not step.questId then return "" end
    if not C_QuestLog or not C_QuestLog.GetQuestObjectives then return "" end

    local objectives = C_QuestLog.GetQuestObjectives(step.questId)
    if type(objectives) ~= "table" or #objectives == 0 then return "" end

    local lines = {}
    for _, obj in ipairs(objectives) do
        local fulfilled = obj.numFulfilled or 0
        local required = obj.numRequired or 0
        -- The game's text already carries the count ("5/5 Iron Pike" or
        -- "Iron Pike: 5/5"); take it off so the count shows once, at the end.
        local text = (obj.text or "Objective")
            :gsub("^%s*%d+%s*/%s*%d+%s+", "")
            :gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
            :gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then text = L["Objective"] end

        local finished = obj.finished or (required > 0 and fulfilled >= required)
        -- Step text icons (StepIcons.lua): kill, loot or use before the name.
        if Engine.StepIcons then text = Engine.StepIcons:Prefix(obj) .. text end
        if finished and Engine:GetSetting("hideFinishedObjectives") then
            -- Left out: only what's still to do shows.
        elseif finished then
            table.insert(lines, (AetherGuide:ThemeText("|cff66ff99%s: %d/%d|r")):format(text, fulfilled, required))
        elseif required > 0 then
            table.insert(lines, (AetherGuide:ThemeText("|cffffd966%s: %d/%d|r")):format(text, fulfilled, required))
        else
            table.insert(lines, (AetherGuide:ThemeText("|cffffd966%s|r")):format(text))
        end
    end
    return table.concat(lines, "   ·   ")
end

-- What's next, as small chips above the buttons: the next three steps. A step
-- whose quest is in your log shows its count so far ("Harvest Watchers 6/15")
-- instead of what to kill; no distances. Click a chip to jump to that step.
chips = {}
do
local CHIP_COUNT, CHIP_H = 3, 18
local chipRow = CreateFrame("Frame", nil, frame)
chipRow:SetHeight(CHIP_H)
chipRow:SetPoint("BOTTOMLEFT", 10, 38)
chipRow:SetPoint("BOTTOMRIGHT", -10, 38)
for i = 1, CHIP_COUNT do
    local chip = CreateFrame("Button", nil, chipRow, "BackdropTemplate")
    chip:SetHeight(CHIP_H)
    ApplyGlassStyle(chip, 0.6)
    Engine.RoundGlass(chip, "pill", true)
    local dot = chip:CreateTexture(nil, "ARTWORK")
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", 6, 0)
    chip.dot = dot
    local fs = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", dot, "RIGHT", 4, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    chip.txt = fs
    chip:SetScript("OnClick", function(self)
        if self.stepIdx then Engine:JumpToStep(self.stepIdx) end
    end)
    chip:SetScript("OnEnter", function(self)
        if not self.full then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.full, 1, 1, 1, 1, true)
        GameTooltip:AddLine(L["Click to jump to this step."], 0.7, 0.7, 0.7)
        if Engine.AddStepTooltip and self.stepIdx then
            local g = Engine:GetActiveGuide()
            if g and g.steps then Engine:AddStepTooltip(GameTooltip, g.steps[self.stepIdx]) end
        end
        GameTooltip:Show()
    end)
    chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chips[i] = chip
end

-- An objective's name without the count the game puts in its text.
local function ObjectiveName(obj)
    local text = (obj.text or "")
        :gsub("^%s*%d+%s*/%s*%d+%s+", "")
        :gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        :gsub("%s+[Ss]lain$", ""):gsub("%s+[Kk]illed$", "")
        :gsub("^%s+", ""):gsub("%s+$", "")
    return text ~= "" and text or L["Objective"]
end

-- A chip's text for a step: its first unfinished objective and count when
-- the quest is in your log, else the step in a few words.
local function ChipText(step)
    if step.action == "COMPLETE" and step.questId and C_QuestLog and C_QuestLog.GetQuestObjectives then
        local objectives = C_QuestLog.GetQuestObjectives(step.questId)
        if type(objectives) == "table" then
            for _, obj in ipairs(objectives) do
                local need = obj.numRequired or 0
                if not obj.finished and need > 0 then
                    return (Engine.StepIcons and Engine.StepIcons:Prefix(obj) or "")
                        .. ("%s %d/%d"):format(ObjectiveName(obj), obj.numFulfilled or 0, need)
                end
            end
        end
    end
    return (Engine.StepIcons and Engine.StepIcons:ForStep(step) or "") .. (Engine:DescribeStep(step) or L["Step"])
end
Engine.TrackerChipText = ChipText -- for tests

local function ChipsWanted()
    return Engine:GetSetting("trackerChips") ~= false and not (AetherGuideDB and AetherGuideDB.compact)
end

RefreshChips = function()
    local guide = Engine:GetActiveGuide()
    local _, idx = Engine:GetActiveStep()
    local list = (ChipsWanted() and guide and idx and Engine.GetUpcomingSteps)
        and Engine:GetUpcomingSteps(guide, idx + 1, CHIP_COUNT) or {}
    local room = (chipRow:GetWidth() or 0) > 0 and chipRow:GetWidth() or 370
    local x, shown = 0, 0
    for i, chip in ipairs(chips) do
        local stepIdx = list[i]
        local step = stepIdx and guide.steps[stepIdx]
        if step then
            local text = ChipText(step)
            chip.txt:SetText(text)
            chip.full, chip.stepIdx = Engine:DescribeStep(step) or text, stepIdx
            local rgb = Engine.Palette.actionRGB[step.action] or { 0.75, 0.75, 0.8 }
            chip.dot:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
            local w = math.floor((chip.txt:GetStringWidth() or 60) + 22)
            local left = room - x
            if left < 50 then chip:Hide()
            else
                w = math.min(w, left)
                chip.txt:SetWidth(w - 20)
                chip:SetWidth(w)
                chip:ClearAllPoints()
                chip:SetPoint("LEFT", chipRow, "LEFT", x, 0)
                chip:Show()
                x, shown = x + w + 5, shown + 1
            end
        else
            chip:Hide()
            chip.stepIdx = nil
        end
    end
    if shown > 0 then chipRow:Show() else chipRow:Hide() end
    -- The note's warning badge sits above the chips when both show.
    utilityBadge:ClearAllPoints()
    local y = shown > 0 and (38 + CHIP_H + 4) or 38
    utilityBadge:SetPoint("BOTTOMLEFT", 10, y)
    utilityBadge:SetPoint("BOTTOMRIGHT", -10, y)
end
Engine.RefreshTrackerChips = RefreshChips

Engine:RegisterSetting({
    key = "trackerChips", section = "display", default = true,
    label = "Show what's next in the tracker",
    tooltip = "The next three steps as small buttons above the tracker's buttons. A quest you're on shows how many you've done.",
    onChange = function() RefreshChips() end,
})
end

-- Objectives sit under the note in the full tracker, and on one line under
-- the step in compact mode (a slim bar), where it grows a little to fit them.
local COMPACT_HEIGHT, COMPACT_WITH_OBJECTIVES = 1, 1 -- 3.6.3: compact is the pill alone
local objectiveLayout
local function LayoutObjectives(compact)
    local mode = compact and "compact" or "full"
    if objectiveLayout == mode then return end
    objectiveLayout = mode
    objectiveText:ClearAllPoints()
    if compact then
        objectiveText:SetPoint("TOPLEFT", actionText, "BOTTOMLEFT", 0, -4)
        objectiveText:SetPoint("RIGHT", actionText, "RIGHT", 0, 0)
        objectiveText:SetWordWrap(false)
    else
        objectiveText:SetPoint("TOPLEFT", noteText, "BOTTOMLEFT", 0, -5)
        objectiveText:SetPoint("TOPRIGHT", noteText, "BOTTOMRIGHT", 0, -5)
        objectiveText:SetWordWrap(true)
    end
end

local UpdateObjectiveProgress
function Engine.RefreshObjectives() if UpdateObjectiveProgress then UpdateObjectiveProgress() end end
function UpdateObjectiveProgress()
    local compact = AetherGuideDB and AetherGuideDB.compact
    LayoutObjectives(compact)
    local step = Engine:GetActiveStep()
    local summary = BuildObjectiveSummary(step)
    if summary ~= "" and not compact then
        objectiveText:SetText(summary)
        objectiveText:Show()
    else
        objectiveText:SetText("")
        objectiveText:Hide()
    end
    if compact then
        local h = summary ~= "" and COMPACT_WITH_OBJECTIVES or COMPACT_HEIGHT
        if math.abs((frame:GetHeight() or 0) - h) > 0.5 then frame:SetHeight(h) end
    end
    RefreshChips()
end

-- Directional Arrow & Distance Calculation (pure world bearing without screen clamp override)
-- With smart travel, the arrow points at the first leg's flight master or dock.
local function TravelHint(step)
    if not Engine.GetTravelHint then return nil end
    local ok, hint = pcall(Engine.GetTravelHint, Engine, step)
    return ok and hint or nil
end

local function GetStepDistanceAndAngle(step)
    local hint = TravelHint(step)
    if hint and hint.blocked then return nil,nil end
    if hint and hint.target and Engine.Travel then
        local me = Engine.Travel:PlayerWorld()
        local t = hint.target
        if me and me.cont == t.cont then
            local dx, dy = t.x - me.x, t.y - me.y
            local facing = AetherGuide.Plain(GetPlayerFacing and GetPlayerFacing()) or 0
            return math.sqrt(dx * dx + dy * dy), math.atan2(dy, dx) - facing
        end
    end
    if Engine:IsHardcoreProfile() and Engine.HardcoreTravel then return nil,nil end
    -- The step's world spot is worked out once and your own position once a
    -- frame (Core.lua), so this runs ten times a second without garbage.
    local tCont, tx, ty = Engine:GetStepWorldPos(step)
    if not tx then return nil, nil end
    local pCont, px, py = Engine:GetPlayerWorldPos()
    if not px or pCont ~= tCont then return nil, nil end
    local dx, dy = tx - px, ty - py
    local facing = AetherGuide.Plain(GetPlayerFacing and GetPlayerFacing()) or 0
    return math.sqrt(dx * dx + dy * dy), math.atan2(dy, dx) - facing
end

-- When the step is in another zone, say where it is above the note, and on
-- another continent say so too, since the arrow can't point across the sea.
local baseNote, shownNote = "", nil
local function WhereLine(step)
    local hint = TravelHint(step)
    if hint and hint.text then
        return AetherGuide:ThemeText("|cffffd966") .. hint.text .. "|r", Engine:GetStepWhere(step)
    end
    if Engine:IsHardcoreProfile() and Engine.HardcoreTravel then return Engine:ColorText("warning",L["Hardcore: no checked path to this step. Watch the road, cliffs and enemies."]),Engine:GetStepWhere(step) end
    local where = Engine:GetStepWhere(step)
    if not where or where.sameZone or not where.zone then return nil, where end
    local _, x, y = Engine:GetStepPoint(step)
    local coords = (x and y and step.x) and (" (%.0f, %.0f)"):format(x * 100, y * 100) or ""
    if where.sameContinent then
        return AetherGuide:ThemeText(L["|cffffd966Head to %s|r%s."]):format(where.zone, coords), where
    end
    local cont = where.continent and L[" in %s"]:format(where.continent) or ""
    return AetherGuide:ThemeText(L["|cffffd966Travel to %s%s|r%s. The arrow points the way once you're on the same continent."]):format(where.zone, cont, coords), where
end

local function UpdateWhere(step)
    local line = step and WhereLine(step)
    local text = line and (baseNote ~= "" and (line .. "\n" .. baseNote) or line) or baseNote
    -- Lines from features (Engine:RegisterNoteLine).
    if step and Engine.GetNoteLines then
        local _, idx, guide = Engine:GetActiveStep()
        local extra = Engine:GetNoteLines(step, guide, idx)
        if #extra > 0 then
            text = (text ~= "" and (text .. "\n") or "") .. table.concat(extra, "\n")
        end
    end
    if text ~= shownNote then
        shownNote = text
        noteText:SetText(text)
    end
end

local whereElapsed = 0
-- What the distance box shows, so the text is only rebuilt when it changes.
local shownDistKey, shownAngle = nil, nil
local function SetDistText(key, text)
    if key ~= shownDistKey then
        shownDistKey = key
        distText:SetText(text)
    end
end
local farZone = { step = nil, zone = nil }
local function UpdateNavigationIndicator()
    local step = Engine:GetActiveStep()
    if not Engine:GetStepPoint(step) then
        arrowTex:Hide()
        shownAngle = nil
        SetDistText("none", "")
        AW:SetArrived(false)
        return
    end

    local dist, angle = GetStepDistanceAndAngle(step)
    AW:SetArrived(dist ~= nil and dist <= AW.ARRIVE_YARDS)
    if dist then
        local meters = Engine.TrackerOptions and Engine:GetSetting("useMeters")
        -- Time instead of yards (ArrowHints.lua): "~40 s" at the speed you move.
        local eta = Engine.ArrowHints and Engine.ArrowHints:TimeText(dist)
        if eta then
            SetDistText("t" .. eta, eta)
        elseif meters then
            local m = math.floor(dist * Engine.TrackerOptions.YARD + 0.5)
            SetDistText("m" .. m, Engine.TrackerOptions.FormatDistance(dist, true))
        elseif dist >= 1000 then
            local tenths = math.floor(dist / 100 + 0.5)
            SetDistText(-tenths, L["%.1fk yds"]:format(tenths / 10))
        else
            local yards = math.floor(dist + 0.5)
            SetDistText(yards, L["%d yds"]:format(yards))
        end
    else
        -- No distance: the step is on another continent (or the game won't say).
        if farZone.step ~= step then
            local where = Engine:GetStepWhere(step)
            farZone.step, farZone.zone = step, where and where.zone or "-- yds"
        end
        SetDistText(farZone.zone, farZone.zone)
    end

    if angle then
        if not shownAngle then arrowTex:Show() end
        -- Smoother arrow (4.0): ease towards the new heading, and hold still
        -- in the last few yards, where your position wobbles more than the step.
        if shownAngle and Engine:GetSetting("smoothArrow") ~= false then
            if dist and dist < 4 then angle = shownAngle
            else
                local d = (angle - shownAngle + math.pi) % (2 * math.pi) - math.pi
                if math.abs(d) < 1.2 then angle = shownAngle + d * 0.5 end
            end
        end
        -- Reduced motion (Motion.lua): hold still until the way clearly changes.
        if Engine.Motion and Engine.Motion:HoldArrow(shownAngle, angle) then angle = shownAngle end
        if not shownAngle or math.abs(angle - shownAngle) > 0.005 then
            shownAngle = angle
            arrowTex:SetRotation(angle)
        end
    else
        arrowTex:Hide()
        shownAngle = nil
    end
end

-- Objective counts only change with the quest log, so refresh them then.
local questLogWatcher = CreateFrame("Frame")
AetherGuide.SafeRegister(questLogWatcher, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(questLogWatcher, "UNIT_QUEST_LOG_CHANGED")
AetherGuide.SafeRegister(questLogWatcher, "QUEST_WATCH_UPDATE")
questLogWatcher:SetScript("OnEvent", Engine:Guard("objectives", function()
    if frame:IsShown() then UpdateObjectiveProgress() end
end))

Engine:RegisterNavigationTask("tracker",0.1,function() return frame:IsVisible() or (AW.frame and AW.frame:IsVisible()) end,UpdateNavigationIndicator)
Engine:RegisterNavigationTask("trackerWhere",0.5,function() return frame:IsVisible() end,function() UpdateWhere(Engine:GetActiveStep()) end)

-- Bottom Control Bar (Left: Import, Export. Right: Skip, Steps, Pin, Prev, Next, then the resize grip; fits the 380px minimum width)
local nextBtn = CreateGlassButton(pill, 58, 26, L["Next"])
Engine.RoundGlass(nextBtn, "pill", true)
nextBtn:SetPoint("RIGHT", pill, "RIGHT", -7, 0)
configBtn:SetPoint("RIGHT", nextBtn, "LEFT", -5, 0)
nextBtn:SetScript("OnClick", function() Engine:NextStep() end)

-- The step's main button is filled with the theme's edge color.
StylePrimary(nextBtn)



local prevBtn = CreateGlassButton(frame, 90, 22, L["Back"])
Engine.RoundGlass(prevBtn, "pill", true)
prevBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 9)
prevBtn:SetScript("OnClick", function() Engine:PreviousStep() end)

-- 3.6.3: the waypoint is on the quest mark in the pill now; this stays hidden.
local pinBtn = CreateGlassButton(frame, 38, 20, L["Pin"])
pinBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 9)
pinBtn:Hide()
pinBtn:SetScript("OnClick", function()
    local currentStep = Engine:GetActiveStep()
    Engine:SetWaypoint(currentStep, true)
end)

local drawerFrame = CreateFrame("Frame", "AetherGuideStepDrawer", frame, "BackdropTemplate")
drawerFrame:SetHeight(126)
drawerFrame:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -3)
drawerFrame:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 0, -3)
ApplyGlassStyle(drawerFrame, 0.78)
Engine.RoundGlass(drawerFrame, 10)
drawerFrame:Hide()

local drawerRows = {}
for i = 1, 5 do
    local row = CreateFrame("Button", nil, drawerFrame)
    row:SetHeight(22)
    row:SetPoint("TOPLEFT", 8, -6 - ((i - 1) * 23))
    row:SetPoint("TOPRIGHT", -8, -6 - ((i - 1) * 23))

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Engine:Tint(hl, "SetColorTexture", "highlight", 0.22)

    local txt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("LEFT", 4, 0)
    txt:SetPoint("RIGHT", -4, 0)
    txt:SetJustifyH("LEFT")
    txt:SetWordWrap(false)
    row.txt = txt

    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if not self.targetStepIdx then return end
        -- Right-click: why this step was passed, ticked off or is waiting (Why.lua).
        if button == "RightButton" and Engine.Why then
            local guide = Engine:GetActiveGuide()
            if guide then Engine.Why:Print(guide, self.targetStepIdx) end
            return
        end
        Engine:JumpToStep(self.targetStepIdx)
    end)

    drawerRows[i] = row
end

local function RefreshStepDrawer()
    if not drawerFrame:IsShown() then return end
    local guide = Engine:GetActiveGuide()
    local _, activeIdx = Engine:GetActiveStep()
    if not guide then
        for _, r in ipairs(drawerRows) do r:Hide() end
        return
    end

    local startIdx = math.max(1, activeIdx or 1)
    for i = 1, 5 do
        local stepIdx = Engine:FindApplicableStep(guide, startIdx, 1)
        local step = stepIdx and guide.steps[stepIdx]
        startIdx = stepIdx and stepIdx + 1 or #guide.steps + 1
        local row = drawerRows[i]
        if step then
            row.targetStepIdx = stepIdx
            local skipped = Engine:IsStepSkipped(guide.id, stepIdx)
            local marker = (stepIdx == activeIdx) and AetherGuide:ThemeText("|cff66ff99>|r ") or "  "
            local note = (Engine.GetStepNote and Engine:GetStepNote(step, guide, stepIdx) or step.note)
                or L["Quest #%s"]:format(tostring(step.questId or 0))
            if skipped then
                row.txt:SetText((AetherGuide:ThemeText("|cff8899aa%s#%d [%s] %s|r")):format(marker, stepIdx, L["SKIPPED"], note))
            else
                row.txt:SetText(("%s#%d [%s] %s"):format(marker, stepIdx, step.action or "STEP", note))
            end
            row:Show()
        else
            row:Hide()
        end
    end
end

local stepsToggleBtn = CreateGlassButton(frame, 90, 22, L["Steps"])
Engine.RoundGlass(stepsToggleBtn, "pill", true)
stepsToggleBtn:SetScript("OnClick", function()
    if drawerFrame:IsShown() then
        drawerFrame:Hide()
        if AetherGuideDB then AetherGuideDB.showStepList = false end
    else
        drawerFrame:Show()
        if AetherGuideDB then AetherGuideDB.showStepList = true end
        RefreshStepDrawer()
    end
end)

local skipBtn = CreateGlassButton(frame, 90, 22, L["Skip"])
Engine.RoundGlass(skipBtn, "pill", true)
skipBtn:SetPoint("LEFT", prevBtn, "RIGHT", 6, 0)
stepsToggleBtn:SetPoint("LEFT", skipBtn, "RIGHT", 6, 0)
-- The three share the width, leaving the corner for the resize grip.
do
    local function SizeButtonRow()
        local w = math.floor(((frame:GetWidth() or 392) - 10 - 24 - 12) / 3)
        if w < 40 then w = 40 end
        prevBtn:SetWidth(w); skipBtn:SetWidth(w); stepsToggleBtn:SetWidth(w)
    end
    frame:HookScript("OnSizeChanged", SizeButtonRow)
    SizeButtonRow()
end
skipBtn:SetScript("OnClick", function() Engine:SkipStep() end)
skipBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Skip Step (Mark Skipped & Advance)"])
    GameTooltip:Show()
end)
skipBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Import Dialog with Bulk Support & Saved Imports Manager
local importDialog = CreateFrame("Frame", "AetherGuideImportDialog", UIParent, "BackdropTemplate")
importDialog:SetSize(390, 256)
importDialog:SetPoint("CENTER")
importDialog:SetFrameStrata("FULLSCREEN_DIALOG")
importDialog:SetToplevel(true)
importDialog:EnableMouse(true)
importDialog:SetClampedToScreen(true)
ApplyGlassStyle(importDialog, 0.97)
importDialog:Hide()

local importTitle = importDialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
importTitle:SetPoint("TOPLEFT", 12, -10)
importTitle:SetText(AetherGuide:ThemeText("|cff66d9ff") .. L["Paste AG1 or AG2 strings (one per line)"] .. "|r")

local importBox = CreateFrame("EditBox", nil, importDialog, "InputBoxTemplate")
importBox:SetMultiLine(true)
importBox:SetSize(360, 42)
importBox:SetPoint("TOPLEFT", 14, -34)
importBox:SetAutoFocus(true)

local importStatus = importDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
importStatus:SetPoint("TOPLEFT", 12, -82)
importStatus:SetPoint("TOPRIGHT", -12, -82)
importStatus:SetJustifyH("LEFT")

do
local savedListLabel = importDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
savedListLabel:SetPoint("TOPLEFT", 12, -102)
savedListLabel:SetText(AetherGuide:ThemeText("|cff66d9ff") .. L["Saved Imported Routes (Click to Delete):"] .. "|r")
end

local savedImportBtns = {}
for i = 1, 3 do
    local b = CreateGlassButton(importDialog, 360, 20, "")
    b:SetPoint("TOPLEFT", 14, -120 - ((i - 1) * 23))
    b:Hide()
    savedImportBtns[i] = b
end

local function RefreshSavedImportsList()
    local imports = Engine:GetSavedImports()
    local ids = {}
    for id in pairs(imports) do table.insert(ids, id) end
    table.sort(ids)

    for i = 1, 3 do
        local btn = savedImportBtns[i]
        local id = ids[i]
        if id then
            local g = Engine:GetGuide(id)
            local title = (g and g.title) or id
            btn:SetText((AetherGuide:ThemeText("|cffff6666[X]|r %s")):format(title))
            btn:SetScript("OnClick", function()
                Engine:DeleteSavedImport(id)
                RefreshSavedImportsList()
            end)
            btn:Show()
        else
            btn:Hide()
        end
    end
end

local confirmImportBtn = CreateGlassButton(importDialog, 90, 22, L["Load Guide"])
confirmImportBtn:SetPoint("BOTTOMRIGHT", -12, 10)
confirmImportBtn:SetScript("OnClick", function()
    local count, lastGuide, errs = Engine:ImportBulkGuideStrings(importBox:GetText(), true)
    if count > 0 and lastGuide then
        importStatus:SetText(AetherGuide:ThemeText(L["|cff66ff99Loaded %d route(s). Active:|r %s"]):format(count, lastGuide.title))
        Engine:SelectGuide(lastGuide.id)
        importBox:SetText("")
        RefreshSavedImportsList()
        if count == 1 and (not errs or #errs == 0) then
            importDialog:Hide()
        end
    else
        importStatus:SetText(AetherGuide:ThemeText("|cffff5555") .. L["Error:"] .. "|r " .. tostring(lastGuide))
    end
end)

local cancelImportBtn = CreateGlassButton(importDialog, 74, 22, L["Close"])
cancelImportBtn:SetPoint("RIGHT", confirmImportBtn, "LEFT", -6, 0)
cancelImportBtn:SetScript("OnClick", function() importDialog:Hide() end)

local importBtn = CreateGlassButton(frame, 48, 20, L["Import"])
importBtn:SetPoint("BOTTOMLEFT", 8, 8)
importBtn:Hide() -- 3.6.3: /ag import, or the settings
importBtn:SetScript("OnClick", function()
    importStatus:SetText("")
    RefreshSavedImportsList()
    importDialog:Show()
end)

-- Export Dialog (Blocks protected = true guides)
local exportDialog = CreateFrame("Frame", "AetherGuideExportDialog", UIParent, "BackdropTemplate")
exportDialog:SetSize(440, 250)
exportDialog:SetPoint("CENTER")
exportDialog:SetFrameStrata("FULLSCREEN_DIALOG")
exportDialog:SetToplevel(true)
exportDialog:EnableMouse(true)
exportDialog:SetClampedToScreen(true)
ApplyGlassStyle(exportDialog, 0.97)
exportDialog:Hide()

local exportTitle = exportDialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
exportTitle:SetPoint("TOPLEFT", 12, -10)
exportTitle:SetText(AetherGuide:ThemeText("|cff66d9ff") .. L["Export Guide (Press Ctrl+C to Copy)"] .. "|r")

local exportModeBtn = CreateGlassButton(exportDialog, 118, 20, L["Format: AG2"])
exportModeBtn:SetPoint("TOPRIGHT", -12, -8)

local exportScroll = CreateFrame("ScrollFrame", "AetherGuideExportScroll", exportDialog, "UIPanelScrollFrameTemplate")
exportScroll:SetPoint("TOPLEFT", 12, -36)
exportScroll:SetPoint("BOTTOMRIGHT", -32, 62)

local exportBox = CreateFrame("EditBox", nil, exportScroll)
exportBox:SetMultiLine(true)
exportBox:SetFontObject(ChatFontNormal)
exportBox:SetSize(390, 140)
exportBox:SetAutoFocus(false)
exportBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    exportDialog:Hide()
end)
exportScroll:SetScrollChild(exportBox)

local exportHint = exportDialog:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
exportHint:SetPoint("BOTTOMLEFT", 12, 38)
exportHint:SetPoint("BOTTOMRIGHT", -12, 38)
exportHint:SetJustifyH("LEFT")
Engine:Tint(exportHint, "SetTextColor", "exportText", 1)

local function RefreshExportContent()
    local guide = (Engine.Recorder and Engine.Recorder:IsRecording() and Engine.Recorder:BuildGuideTable())
        or Engine:GetActiveGuide()
    if not guide then
        exportBox:SetText("")
        exportHint:SetText(AetherGuide:ThemeText("|cffff5555") .. L["Select an active guide or record steps first."] .. "|r")
        return
    end

    if guide.protected then
        exportBox:SetText("")
        exportHint:SetText(AetherGuide:ThemeText("|cffff5555") .. L["This campaign route is protected and cannot be exported."] .. "|r")
        return
    end

    local output, err
    if exportMode == "LUA" then
        exportModeBtn:SetText(L["Format: Lua Table"])
        output, err = Engine:ExportGuideToLua(guide)
    else
        exportModeBtn:SetText(L["Format: AG2"])
        output, err = Engine:ExportGuideToString(guide)
    end

    if not output then
        exportBox:SetText("")
        exportHint:SetText(AetherGuide:ThemeText("|cffff5555") .. L["Export failed:"] .. "|r " .. tostring(err))
        return
    end

    exportHint:SetText(AetherGuide:ThemeText(L["Guide: |cff66d9ff%s|r (%d steps) — Highlighted for Ctrl+C"]):format(guide.title, #guide.steps))
    exportBox:SetText(output)
    exportBox:SetCursorPosition(0)
    exportBox:SetFocus()
    exportBox:HighlightText()
end

local function OpenExportForActiveGuide()
    exportDialog:Show()
    RefreshExportContent()
end

exportModeBtn:SetScript("OnClick", function()
    exportMode = (exportMode == "STRING") and "LUA" or "STRING"
    RefreshExportContent()
end)

local selectAllBtn = CreateGlassButton(exportDialog, 84, 22, L["Select All"])
selectAllBtn:SetPoint("BOTTOMLEFT", 12, 10)
selectAllBtn:SetScript("OnClick", function()
    exportBox:SetFocus()
    exportBox:HighlightText()
end)

local closeExportBtn = CreateGlassButton(exportDialog, 74, 22, L["Close"])
closeExportBtn:SetPoint("BOTTOMRIGHT", -12, 10)
closeExportBtn:SetScript("OnClick", function()
    exportBox:ClearFocus()
    exportDialog:Hide()
end)

local exportBtn = CreateGlassButton(frame, 48, 20, L["Export"])
exportBtn:SetPoint("LEFT", importBtn, "RIGHT", 3, 0)
exportBtn:Hide() -- 3.6.3: /ag export, or the settings
exportBtn:SetScript("OnClick", OpenExportForActiveGuide)
-- Features add small buttons beside it (BugButton.lua); they hide with it in compact mode.
Engine.trackerExportButton = exportBtn

-- Step Inspector & Route Validator Dialog
local inspectorDialog = CreateFrame("Frame", "AetherGuideInspectorDialog", UIParent, "BackdropTemplate")
inspectorDialog:SetSize(450, 290)
inspectorDialog:SetPoint("CENTER")
inspectorDialog:SetFrameStrata("FULLSCREEN_DIALOG")
inspectorDialog:SetToplevel(true)
inspectorDialog:EnableMouse(true)
inspectorDialog:SetClampedToScreen(true)
ApplyGlassStyle(inspectorDialog, 0.97)
inspectorDialog:Hide()

local inspectorTitle = inspectorDialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
inspectorTitle:SetPoint("TOPLEFT", 14, -12)
inspectorTitle:SetText(AetherGuide:ThemeText("|cff66d9ffAetherGuide — ") .. L["Step Inspector & Route Audit"] .. "|r")

local inspectorScroll = CreateFrame("ScrollFrame", "AetherGuideInspectorScroll", inspectorDialog, "UIPanelScrollFrameTemplate")
inspectorScroll:SetPoint("TOPLEFT", 12, -36)
inspectorScroll:SetPoint("BOTTOMRIGHT", -32, 42)

local inspectorBox = CreateFrame("EditBox", nil, inspectorScroll)
inspectorBox:SetMultiLine(true)
inspectorBox:SetFontObject(ChatFontNormal)
inspectorBox:SetSize(400, 210)
inspectorBox:SetAutoFocus(false)
inspectorBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    inspectorDialog:Hide()
end)
inspectorScroll:SetScrollChild(inspectorBox)

local function RefreshInspectorContent(showAudit)
    inspectorTitle:SetText(AetherGuide:ThemeText("|cff66d9ffAetherGuide — ") .. L["Step Inspector & Route Audit"] .. "|r")
    local guide = Engine:GetActiveGuide()
    local step, idx = Engine:GetActiveStep()
    local lines = {}

    if showAudit then
        local audit = Engine:ValidateAllGuides()
        table.insert(lines, L["=== Route Audit: %d Guides  ·  %d Steps ==="]:format(audit.totalGuides, audit.totalSteps))
        if #audit.issues == 0 then
            table.insert(lines, L["All registered guides passed coordinate & quest ID checks."])
        else
            for _, iss in ipairs(audit.issues) do
                table.insert(lines, "- " .. iss)
            end
        end
    else
        local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or 0
        local pos = (mapId > 0 and C_Map.GetPlayerMapPosition) and C_Map.GetPlayerMapPosition(mapId, "player")
        local px = pos and (pos.x * 100) or 0
        local py = pos and (pos.y * 100) or 0
        table.insert(lines, L["Player Live Position: MapID=%d  X=%.1f  Y=%.1f"]:format(mapId, px, py))
        table.insert(lines, "----------------------------------------")
        if guide and step then
            table.insert(lines, L["Guide ID: %s"]:format(guide.id))
            table.insert(lines, L["Step #%d / %d   ·   Action: %s"]:format(idx or 1, #guide.steps, tostring(step.action)))
            table.insert(lines, L["Quest ID: %s   ·   NPC ID: %s"]:format(tostring(step.questId or 0), tostring(step.npcId or "none")))
            table.insert(lines, L["Target MapID: %s   ·   Coords: %.1f, %.1f"]:format(tostring(step.zoneMapId or 0), tonumber(step.x) or 0, tonumber(step.y) or 0))
            table.insert(lines, L["Note: %s"]:format(tostring(step.note or "")))
        else
            table.insert(lines, L["No active step selected."])
        end
    end

    inspectorBox:SetText(table.concat(lines, "\n"))
    inspectorBox:SetCursorPosition(0)
end

local inspectStepBtn = CreateGlassButton(inspectorDialog, 96, 22, L["Current Step"])
inspectStepBtn:SetPoint("BOTTOMLEFT", 12, 10)
inspectStepBtn:SetScript("OnClick", function() RefreshInspectorContent(false) end)

local runAuditBtn = CreateGlassButton(inspectorDialog, 104, 22, L["Validate Routes"])
runAuditBtn:SetPoint("LEFT", inspectStepBtn, "RIGHT", 6, 0)
runAuditBtn:SetScript("OnClick", function() RefreshInspectorContent(true) end)

local bugReportBtn = CreateGlassButton(inspectorDialog, 90, 22, L["Bug Report"])
bugReportBtn:SetPoint("LEFT", runAuditBtn, "RIGHT", 6, 0)
bugReportBtn:SetScript("OnClick", function() if Engine.OpenBugReport then Engine.OpenBugReport() end end)

local closeInspectorBtn = CreateGlassButton(inspectorDialog, 74, 22, L["Close"])
closeInspectorBtn:SetPoint("BOTTOMRIGHT", -12, 10)
closeInspectorBtn:SetScript("OnClick", function()
    inspectorBox:ClearFocus()
    inspectorDialog:Hide()
end)

local function OpenInspectorDialog(auditMode)
    inspectorDialog:Show()
    RefreshInspectorContent(auditMode)
end

-- /ag bug: the report, selected, ready to copy with Ctrl+C.
local function OpenBugReport()
    inspectorDialog:Show()
    inspectorTitle:SetText(AetherGuide:ThemeText("|cff66d9ffAetherGuide — ") .. L["Bug Report"] .. "|r  " .. L["(Ctrl+C to copy)"])
    inspectorBox:SetText(Engine:BuildBugReport())
    inspectorBox:SetFocus()
    inspectorBox:HighlightText()
end
Engine.OpenBugReport = OpenBugReport
-- Any text to copy, in the same window (settings sharing and others).
function Engine.OpenCopyText(title, text)
    inspectorDialog:Show()
    inspectorTitle:SetText(Engine:ColorText("accent", title) .. "  " .. L["(Ctrl+C to copy)"])
    inspectorBox:SetText(text); inspectorBox:SetFocus(); inspectorBox:HighlightText()
end
function Engine.OpenVerificationExport(text)
    inspectorDialog:Show()
    inspectorTitle:SetText(Engine:ColorText("accent",L["Quest verification export"]).."  "..L["(Ctrl+C to copy)"])
    inspectorBox:SetText(text); inspectorBox:SetFocus(); inspectorBox:HighlightText()
end

-- Glass Theme Settings Dialog
local settingsDialog = CreateFrame("Frame", "AetherGuideSettingsDialog", UIParent, "BackdropTemplate")
-- Escape closes AetherGuide's windows like every other WoW window.
if UISpecialFrames then
    for _, name in ipairs({ "AetherGuideImportDialog", "AetherGuideExportDialog", "AetherGuideInspectorDialog", "AetherGuideSettingsDialog" }) do
        table.insert(UISpecialFrames, name)
    end
end
-- Sections down the left, the chosen section's rows on the right; the window
-- keeps one size however many settings features register (rows scroll).
local SETTINGS_W, SETTINGS_H, NAV_W = 470, 430, 118
local CONTENT_X = 14 + NAV_W + 10
settingsDialog:SetSize(SETTINGS_W, SETTINGS_H)
settingsDialog:SetPoint("CENTER")
settingsDialog:SetFrameStrata("FULLSCREEN_DIALOG")
settingsDialog:SetToplevel(true)
settingsDialog:EnableMouse(true)
settingsDialog:SetClampedToScreen(true)
ApplyGlassStyle(settingsDialog, 0.97)
settingsDialog:Hide()

local settingsTitle = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
settingsTitle:SetPoint("TOPLEFT", 14, -10)
settingsTitle:SetText(L["AetherGuide settings"])
Engine.AddHeaderBand(settingsDialog, 32)
Engine:StyleTitle(settingsTitle, 15)

local function ApplyLiveGlassTheme()
    local cfg = GetGlassConfig()
    local bc = cfg.borderColor or { 0.45, 0.82, 1.0, 0.60 }

    frame:SetScale(cfg.scale or 1.0)
    Engine:RefreshSharedGlass()
    ApplyGlassStyle(frame, cfg.bgAlpha or 0.66, bc[1], bc[2], bc[3], bc[4])
    AW:ApplyTheme(cfg)
    progressFill:SetColorTexture(math.min(1, bc[1] * 1.35), math.min(1, bc[2] * 1.35), math.min(1, bc[3] * 1.35), 0.95)
    Engine:RecolorHeaderBands()
    Engine:StyleTitle(selectorText, 13)
    Engine:StyleTitle(settingsTitle, 15)
    StylePrimary(nextBtn, bc)
    for _, chip in ipairs(chips) do ApplyGlassStyle(chip, 0.6, bc[1], bc[2], bc[3], (bc[4] or 0.6) * 0.45) end
    ApplyGlassStyle(selectorBtn, 0, bc[1], bc[2], bc[3], 0) -- sits on the header band
    ApplyGlassStyle(menuFrame, 0.90, bc[1], bc[2], bc[3], bc[4])
    ApplyGlassStyle(pill, cfg.bgAlpha or 0.66, bc[1], bc[2], bc[3], bc[4])
    pill.mark:SetBackdropBorderColor(bc[1], bc[2], bc[3], 1)
    Engine:StyleTitle(pill.title, 14)
    Engine:StyleTitle(pill.mark.glyph, 17)
    ApplyGlassStyle(importDialog, 0.97, bc[1], bc[2], bc[3], bc[4])
    ApplyGlassStyle(exportDialog, 0.97, bc[1], bc[2], bc[3], bc[4])
    ApplyGlassStyle(settingsDialog, 0.97, bc[1], bc[2], bc[3], bc[4])
    ApplyGlassStyle(inspectorDialog, 0.97, bc[1], bc[2], bc[3], bc[4])
    ApplyGlassStyle(drawerFrame, 0.78, bc[1], bc[2], bc[3], bc[4])

    topSheen:SetColorTexture(bc[1], bc[2], bc[3], 0.12)
    arrowTex:SetVertexColor(Engine:HexRGB(Engine:EdgeHex()))
    -- Lets features (Accessibility.lua) put their look back on top of the theme.
    Engine:FireEvent("GLASS_THEME_APPLIED")
end

-- Public theme-sync API for Fantasy Glass UI
function Engine:SyncExternalGlassTheme(opts)
    if type(opts) ~= "table" or not AetherGuideDB then return end
    AetherGuideDB.glass = AetherGuideDB.glass or {}
    if type(opts.bgAlpha) == "number" then
        AetherGuideDB.glass.bgAlpha = opts.bgAlpha
    end
    if type(opts.scale) == "number" then
        AetherGuideDB.glass.scale = opts.scale
    end
    if type(opts.borderColor) == "table" and #opts.borderColor >= 3 then
        AetherGuideDB.glass.borderColor = {
            opts.borderColor[1],
            opts.borderColor[2],
            opts.borderColor[3],
            opts.borderColor[4] or 0.60,
        }
    end
    ApplyLiveGlassTheme()
end

local opacityLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
opacityLabel:SetPoint("TOPLEFT", 16, -42)

local opacitySlider = CreateGlassSlider(settingsDialog, "AetherGuideOpacitySlider")
opacitySlider:SetWidth(294)
opacitySlider:SetPoint("TOPLEFT", 16, -58)
opacitySlider:SetMinMaxValues(0.20, 0.95)
opacitySlider:SetValueStep(0.05)
opacitySlider:SetObeyStepOnDrag(true)
opacitySlider.Low:SetText("20%")
opacitySlider.High:SetText("95%")
opacitySlider.Text:SetText("")

local scaleLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
scaleLabel:SetPoint("TOPLEFT", 16, -96)

local scaleSlider = CreateGlassSlider(settingsDialog, "AetherGuideScaleSlider")
scaleSlider:SetWidth(294)
scaleSlider:SetPoint("TOPLEFT", 16, -112)
scaleSlider:SetMinMaxValues(0.75, 1.35)
scaleSlider:SetValueStep(0.05)
scaleSlider:SetObeyStepOnDrag(true)
scaleSlider.Low:SetText("75%")
scaleSlider.High:SetText("135%")
scaleSlider.Text:SetText("")

local tintLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
tintLabel:SetPoint("TOPLEFT", 16, -150)
tintLabel:SetText(L["Glass Border Tint:"])

local swatches = {}
for i, preset in ipairs(THEME_PRESETS) do
    local sw = CreateFrame("Button", nil, settingsDialog, "BackdropTemplate")
    swatches[i] = sw
    sw:SetSize(52, 22)
    sw:SetPoint("TOPLEFT", 16 + ((i - 1) * 60), -168)
    sw:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        tile = false,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    sw:SetBackdropColor(preset.r * 0.35, preset.g * 0.35, preset.b * 0.35, 0.85)
    sw:SetBackdropBorderColor(preset.r, preset.g, preset.b, 0.95)

    local dot = sw:CreateTexture(nil, "OVERLAY")
    dot:SetSize(10, 10)
    dot:SetPoint("CENTER")
    dot:SetColorTexture(preset.r, preset.g, preset.b, 1.0)

    sw:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L[preset.name])
        GameTooltip:Show()
    end)
    sw:SetScript("OnLeave", function() GameTooltip:Hide() end)
    sw:SetScript("OnClick", function()
        if AetherGuideDB then
            AetherGuideDB.glass = AetherGuideDB.glass or {}
            AetherGuideDB.glass.borderColor = { preset.r, preset.g, preset.b, preset.a }
        end
        ApplyLiveGlassTheme()
    end)
end

local autoPinLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
autoPinLabel:SetPoint("TOPLEFT", 16, -198)
autoPinLabel:SetText(L["Auto-Pin Waypoints:"])
local autoPinBtn = CreateGlassButton(settingsDialog, 126, 20, "")
autoPinBtn:SetPoint("TOPRIGHT", -16, -195)

local soundLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
soundLabel:SetPoint("TOPLEFT", 16, -222)
soundLabel:SetText(L["Step Audio Chimes:"])
local soundBtn = CreateGlassButton(settingsDialog, 126, 20, "")
soundBtn:SetPoint("TOPRIGHT", -16, -219)

local zoneSuggestLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
zoneSuggestLabel:SetPoint("TOPLEFT", 16, -246)
zoneSuggestLabel:SetText(L["Zone Auto-Suggest:"])
local zoneSuggestBtn = CreateGlassButton(settingsDialog, 126, 20, "")
zoneSuggestBtn:SetPoint("TOPRIGHT", -16, -243)

local lockLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lockLabel:SetPoint("TOPLEFT", 16, -270)
lockLabel:SetText(L["Lock Tracker Position:"])
local lockBtn = CreateGlassButton(settingsDialog, 126, 20, "")
lockBtn:SetPoint("TOPRIGHT", -16, -267)

local rewardLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
rewardLabel:SetPoint("TOPLEFT", 16, -296)
rewardLabel:SetText(L["Auto-Pick Quest Rewards:"])
local rewardBtn = CreateGlassButton(settingsDialog, 126, 20, "")
rewardBtn:SetPoint("TOPRIGHT", -16, -293)
rewardBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Take the best reward for your class when a route quest offers a choice"])
    GameTooltip:Show()
end)
rewardBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local minimapLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
minimapLabel:SetPoint("TOPLEFT", 16, -322)
minimapLabel:SetText(L["Minimap Button:"])
local minimapToggleBtn = CreateGlassButton(settingsDialog, 126, 20, "")
minimapToggleBtn:SetPoint("TOPRIGHT", -16, -319)

-- The minimap button is created further down, so look it up by name.
local function ApplyMinimapVisibility()
    local btn = _G.AetherGuideMinimapButton
    if btn then btn:SetShown(not (AetherGuideDB and AetherGuideDB.showMinimap == false)) end
end
Engine.ApplyMinimapVisibility = ApplyMinimapVisibility

local travelLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
travelLabel:SetPoint("TOPLEFT", 16, -348)
travelLabel:SetText(L["Smart Travel:"])
local travelBtn = CreateGlassButton(settingsDialog, 126, 20, "")
travelBtn:SetPoint("TOPRIGHT", -16, -345)
travelBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Suggest flight paths, boats, zeppelins and your Hearthstone when they're quicker than running"])
    GameTooltip:Show()
end)
travelBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local autoLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
autoLabel:SetPoint("TOPLEFT", 16, -374)
autoLabel:SetText(L["Take & Hand In Route Quests:"])
local autoBtn = CreateGlassButton(settingsDialog, 126, 20, "")
autoBtn:SetPoint("TOPRIGHT", -16, -371)
autoBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Accept and turn in the route's quests when you talk to a quest giver. Hold Shift to do it yourself."])
    GameTooltip:Show()
end)
autoBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local gearLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
gearLabel:SetPoint("TOPLEFT", 16, -400)
gearLabel:SetText(L["Gear Advisor:"])
local gearBtn = CreateGlassButton(settingsDialog, 126, 20, "")
gearBtn:SetPoint("TOPRIGHT", -16, -397)
gearBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Mark upgrades in item tooltips and offer to equip upgrades from your bags"])
    GameTooltip:Show()
end)
gearBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local profileLabel = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
profileLabel:SetPoint("TOPLEFT", 16, -426)
profileLabel:SetText(L["Quick Layout Profiles:"])

local ApplyCompactMode
local SyncAllSettingsStates -- defined below, after the settings buttons

local profileButtons = {}
for i, prof in ipairs(LAYOUT_PROFILES) do
    local pBtn = CreateGlassButton(settingsDialog, 96, 20, L[prof.name:match("^%S+")])
    pBtn:SetPoint("TOPLEFT", 16 + ((i - 1) * 101), -444)
    profileButtons[i] = pBtn
    pBtn:SetScript("OnClick", function()
        if AetherGuideDB then
            AetherGuideDB.compact = prof.compact
            AetherGuideDB.glass = {
                bgAlpha = prof.bgAlpha,
                scale = prof.scale,
                borderColor = { prof.borderColor[1], prof.borderColor[2], prof.borderColor[3], prof.borderColor[4] },
                profileName = prof.name,
            }
        end
        if SyncAllSettingsStates then SyncAllSettingsStates() end
        ApplyLiveGlassTheme()
        if ApplyCompactMode then ApplyCompactMode() end
    end)
    pBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L[prof.name])
        GameTooltip:Show()
    end)
    pBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function SyncAllSettingsStates()
    local cfg = GetGlassConfig()
    local alpha = cfg.bgAlpha or 0.66
    local scale = cfg.scale or 1.0
    opacitySlider:SetValue(alpha)
    scaleSlider:SetValue(scale)
    opacityLabel:SetText(L["Glass Opacity: %d%%"]:format(math.floor(alpha * 100 + 0.5)))
    scaleLabel:SetText(L["Tracker Scale: %d%%"]:format(math.floor(scale * 100 + 0.5)))

    local pinOn = not (AetherGuideDB and AetherGuideDB.autoWaypoint == false)
    local soundOn = not (AetherGuideDB and AetherGuideDB.soundEnabled == false)
    local zoneOn = not (AetherGuideDB and AetherGuideDB.autoSuggestZone == false)
    local lockedOn = AetherGuideDB and AetherGuideDB.locked == true
    local rewardOn = not (AetherGuideDB and AetherGuideDB.autoPickReward == false)
    rewardBtn:SetText(OnOff(rewardOn))

    autoPinBtn:SetText(OnOff(pinOn))
    soundBtn:SetText(OnOff(soundOn))
    zoneSuggestBtn:SetText(OnOff(zoneOn))
    lockBtn:SetText(lockedOn and (AetherGuide:ThemeText("|cffffd966") .. L["LOCKED"] .. "|r") or (AetherGuide:ThemeText("|cff66ff99") .. L["UNLOCKED"] .. "|r"))
    local minimapOn = not (AetherGuideDB and AetherGuideDB.showMinimap == false)
    minimapToggleBtn:SetText(minimapOn and (AetherGuide:ThemeText("|cff66ff99") .. L["SHOWN"] .. "|r") or (AetherGuide:ThemeText("|cffff5555") .. L["HIDDEN"] .. "|r"))
    local travelOn = not (AetherGuideDB and AetherGuideDB.smartTravel == false)
    travelBtn:SetText(OnOff(travelOn))
    autoBtn:SetText(OnOff(AetherGuideDB and AetherGuideDB.autoInteract))
    local gearOn = not (AetherGuideDB and AetherGuideDB.gearAdvisor == false)
    gearBtn:SetText(OnOff(gearOn))
end

opacitySlider:SetScript("OnValueChanged", function(_, value)
    local rounded = tonumber(("%.2f"):format(value)) or 0.66
    opacityLabel:SetText(L["Glass Opacity: %d%%"]:format(math.floor(rounded * 100 + 0.5)))
    if AetherGuideDB then
        AetherGuideDB.glass = AetherGuideDB.glass or {}
        AetherGuideDB.glass.bgAlpha = rounded
    end
    ApplyLiveGlassTheme()
end)

scaleSlider:SetScript("OnValueChanged", function(_, value)
    local rounded = tonumber(("%.2f"):format(value)) or 1.0
    scaleLabel:SetText(L["Tracker Scale: %d%%"]:format(math.floor(rounded * 100 + 0.5)))
    if AetherGuideDB then
        AetherGuideDB.glass = AetherGuideDB.glass or {}
        AetherGuideDB.glass.scale = rounded
    end
    ApplyLiveGlassTheme()
end)

autoPinBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.autoWaypoint = not (AetherGuideDB.autoWaypoint ~= false) end
    SyncAllSettingsStates()
end)

rewardBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.autoPickReward = not (AetherGuideDB.autoPickReward ~= false) end
    SyncAllSettingsStates()
end)

soundBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.soundEnabled = not (AetherGuideDB.soundEnabled ~= false) end
    SyncAllSettingsStates()
end)

zoneSuggestBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.autoSuggestZone = not (AetherGuideDB.autoSuggestZone ~= false) end
    SyncAllSettingsStates()
end)

gearBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.gearAdvisor = AetherGuideDB.gearAdvisor == false end
    SyncAllSettingsStates()
end)

autoBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.autoInteract = not AetherGuideDB.autoInteract end
    SyncAllSettingsStates()
end)

travelBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.smartTravel = AetherGuideDB.smartTravel == false end
    if Engine.ResetTravelHint then Engine:ResetTravelHint() end
    SyncAllSettingsStates()
end)

minimapToggleBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.showMinimap = AetherGuideDB.showMinimap == false end
    ApplyMinimapVisibility()
    SyncAllSettingsStates()
end)

lockBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.locked = not (AetherGuideDB.locked == true) end
    SyncAllSettingsStates()
end)

local resetThemeBtn = CreateGlassButton(settingsDialog, 86, 22, L["Reset Theme"])
resetThemeBtn:SetPoint("BOTTOMLEFT", 12, 10)
resetThemeBtn:SetScript("OnClick", function()
    if AetherGuideDB then
        AetherGuideDB.glass = {
            bgAlpha = 0.66,
            scale = 1.0,
            borderColor = { 0.45, 0.82, 1.0, 0.60 },
            profileName = "Full Quest HUD",
        }
    end
    SyncAllSettingsStates()
    ApplyLiveGlassTheme()
end)

local inspectFromSettingsBtn = CreateGlassButton(settingsDialog, 84, 22, L["Inspector"])
inspectFromSettingsBtn:SetPoint("LEFT", resetThemeBtn, "RIGHT", 6, 0)
inspectFromSettingsBtn:SetScript("OnClick", function()
    settingsDialog:Hide()
    OpenInspectorDialog(false)
end)

local closeSettingsBtn = CreateGlassButton(settingsDialog, 70, 22, L["Close"])
closeSettingsBtn:SetPoint("BOTTOMRIGHT", -12, 10)
closeSettingsBtn:SetScript("OnClick", function() settingsDialog:Hide() end)

-- The settings window's sections (Registry.lua: SETTING_SECTIONS). "Look"
-- holds the glass theme; every other section lists on/off rows: the
-- built-in ones below, then those features register with RegisterSetting
-- (def.section says where; anything else goes under "Other").
-- tip: the row's one-line explanation (SettingsSearch.lua shows it and searches it).
local builtinRows = {
    { label = zoneSuggestLabel, btn = zoneSuggestBtn, section = "quests",
      tip = "When you enter a zone, offer a guide for it if you have one." },
    { label = autoLabel, btn = autoBtn, section = "quests",
      tip = "Accept and turn in the route's quests when you talk to a quest giver. Hold Shift to do it yourself." },
    { label = rewardLabel, btn = rewardBtn, section = "quests",
      tip = "Take the best reward for your class when a route quest offers a choice" },
    { label = travelLabel, btn = travelBtn, section = "travel",
      tip = "Suggest flight paths, boats, zeppelins and your Hearthstone when they're quicker than running" },
    { label = gearLabel, btn = gearBtn, section = "gear",
      tip = "Mark upgrades in item tooltips and offer to equip upgrades from your bags" },
    { label = autoPinLabel, btn = autoPinBtn, section = "map",
      tip = "Put a waypoint on the map for each new step." },
    { label = lockLabel, btn = lockBtn, section = "display",
      tip = "Stop the tracker from being moved or resized by accident." },
    { label = soundLabel, btn = soundBtn, section = "display",
      tip = "Play a short sound when a step is done." },
    { label = minimapLabel, btn = minimapToggleBtn, section = "display",
      tip = "Show AetherGuide's button by the minimap." },
}
Engine.settingsBuiltinRows = builtinRows
local lookWidgets = { opacityLabel, opacitySlider, scaleLabel, scaleSlider, tintLabel, profileLabel }
for _, w in ipairs(swatches) do lookWidgets[#lookWidgets + 1] = w end
for _, w in ipairs(profileButtons) do lookWidgets[#lookWidgets + 1] = w end

local ROW, TOP_Y = 26, -40
local VIEW_ROWS = math.floor((SETTINGS_H - 40 - 48) / ROW)
local currentSection, scrollOffset = "look", 0
local extraRows, navButtons = {}, {}
local navSeparator = settingsDialog:CreateTexture(nil, "ARTWORK")
Engine:Tint(navSeparator, "SetColorTexture", "border", 0.25)
navSeparator:SetWidth(1)
navSeparator:SetPoint("TOPLEFT", 14 + NAV_W + 4, -36)
navSeparator:SetPoint("BOTTOMLEFT", 14 + NAV_W + 4, 42)
local moreText = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
moreText:SetPoint("BOTTOMRIGHT", -18, 40)

local function PlaceLook(show)
    local x = CONTENT_X
    opacityLabel:ClearAllPoints(); opacityLabel:SetPoint("TOPLEFT", x, -42)
    opacitySlider:ClearAllPoints(); opacitySlider:SetPoint("TOPLEFT", x, -58)
    opacitySlider:SetWidth(SETTINGS_W - x - 20)
    scaleLabel:ClearAllPoints(); scaleLabel:SetPoint("TOPLEFT", x, -96)
    scaleSlider:ClearAllPoints(); scaleSlider:SetPoint("TOPLEFT", x, -112)
    scaleSlider:SetWidth(SETTINGS_W - x - 20)
    tintLabel:ClearAllPoints(); tintLabel:SetPoint("TOPLEFT", x, -150)
    for i, sw in ipairs(swatches) do
        sw:ClearAllPoints(); sw:SetPoint("TOPLEFT", x + (i - 1) * 60, -168)
    end
    profileLabel:ClearAllPoints(); profileLabel:SetPoint("TOPLEFT", x, -206)
    for i, b in ipairs(profileButtons) do
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", x + (i - 1) * 101, -224)
    end
    for _, w in ipairs(lookWidgets) do w:SetShown(show) end
end

-- The rows of one section, in order: built-in first, then registered.
local function SectionRows(id)
    local rows = {}
    for _, r in ipairs(builtinRows) do
        if r.section == id then rows[#rows + 1] = r end
    end
    for i, def in ipairs(Engine.settingDefs or {}) do
        if Engine:GetSettingSection(def) == id then
            local row = extraRows[i]
            if not row then
                row = {}
                row.label = settingsDialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                row.btn = CreateGlassButton(settingsDialog, 96, 20, "")
                row.btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
                extraRows[i] = row
            end
            row.def = def
            row.label:SetText(L[def.label] .. ":")
            row.btn:SetScript("OnEnter", function(self)
                if not def.tooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(L[def.tooltip], nil, nil, nil, nil, true)
                GameTooltip:Show()
            end)
            row.btn:SetScript("OnClick", function()
                -- def.choices: { { value = ..., label = "..." }, ... } cycles; otherwise on/off.
                local nextValue = not Engine:GetSetting(def.key)
                if def.choices then nextValue = Engine:NextSettingChoice(def) end
                Engine:SetSetting(def.key, nextValue)
                SyncAllSettingsStates()
            end)
            row.btn:SetText(def.choices and Engine:SettingChoiceLabel(def) or OnOff(Engine:GetSetting(def.key)))
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- Sections that have something to show (Look always does).
local function VisibleSections()
    local out = {}
    for _, sec in ipairs(Engine.SETTING_SECTIONS or {}) do
        if sec.id == "look" or #SectionRows(sec.id) > 0 then out[#out + 1] = sec end
    end
    return out
end

local function LayoutSettings()
    -- Build every row (VisibleSections does), hide them all, then place the
    -- current section's.
    local sections = VisibleSections()
    for _, r in ipairs(builtinRows) do r.label:Hide(); r.btn:Hide() end
    for _, r in pairs(extraRows) do r.label:Hide(); r.btn:Hide() end
    local found = false
    for _, sec in ipairs(sections) do if sec.id == currentSection then found = true end end
    if not found then currentSection, scrollOffset = "look", 0 end
    -- Settings search (SettingsSearch.lua): rows from every section that match,
    -- and the sections they come from lit up.
    local search = Engine.SettingsSearch
    local searching = search and search:Active()
    local hits = searching and search:Rows(sections, SectionRows) or nil
    for i, sec in ipairs(sections) do
        local b = navButtons[i]
        if not b then
            b = CreateGlassButton(settingsDialog, NAV_W, 22, "")
            b:SetScript("OnClick", function(self)
                currentSection, scrollOffset = self.sectionId, 0
                if Engine.SettingsSearch then Engine.SettingsSearch:Clear() end
                LayoutSettings()
            end)
            navButtons[i] = b
        end
        b.sectionId = sec.id
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 14, -40 - (i - 1) * 25)
        b:SetText(L[sec.label])
        if (searching and hits.sections[sec.id]) or (not searching and sec.id == currentSection) then
            StylePrimary(b)
        else
            ApplyGlassStyle(b, 0.52)
            if b.label.SetTextColor then b.label:SetTextColor(1, 1, 1) end
        end
        b:Show()
    end
    for i = #sections + 1, #navButtons do navButtons[i]:Hide() end

    PlaceLook(not searching and currentSection == "look")
    moreText:SetText("")
    if searching then search:ShowEmpty(#hits.rows == 0) end
    if currentSection == "look" and not searching then return end

    local rows = searching and hits.rows or SectionRows(currentSection)
    local maxOffset = math.max(0, #rows - VIEW_ROWS)
    scrollOffset = math.max(0, math.min(scrollOffset, maxOffset))
    for i, r in ipairs(rows) do
        local slot = i - scrollOffset
        if slot >= 1 and slot <= VIEW_ROWS then
            local y = TOP_Y - 4 - (slot - 1) * ROW
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", CONTENT_X, y)
            r.label:SetWidth(SETTINGS_W - CONTENT_X - 96 - 26)
            r.label:SetJustifyH("LEFT")
            r.btn:ClearAllPoints()
            r.btn:SetPoint("TOPRIGHT", -16, y + 3)
            r.btn:SetWidth(96)
            r.label:Show(); r.btn:Show()
        end
    end
    if maxOffset > 0 then
        moreText:SetText(L["Scroll for more (%d of %d)"]:format(math.min(#rows, scrollOffset + VIEW_ROWS), #rows))
    end
end
Engine.LayoutSettings = LayoutSettings

settingsDialog:EnableMouseWheel(true)
settingsDialog:SetScript("OnMouseWheel", function(_, delta)
    scrollOffset = scrollOffset - (delta or 0)
    LayoutSettings()
end)

-- Open the settings window on one section ("look", "quests", ...).
function Engine:ShowSettingsSection(id)
    currentSection, scrollOffset = id or "look", 0
    SyncAllSettingsStates()
    LayoutSettings()
    settingsDialog:Show()
end
-- What the window shows now, for tests: the section and its visible row labels.
function Engine:GetShownSettings()
    local labels = {}
    for _, r in ipairs(builtinRows) do
        if r.label:IsShown() then labels[#labels + 1] = r.label:GetText() end
    end
    for _, r in pairs(extraRows) do
        if r.label:IsShown() then labels[#labels + 1] = r.label:GetText() end
    end
    return currentSection, labels
end

Engine:RegisterCallback("SETTING_CHANGED", function()
    if settingsDialog:IsShown() then LayoutSettings() end
end)

OpenSettingsDialog = function()
    SyncAllSettingsStates()
    LayoutSettings()
    settingsDialog:Show()
end

-- Show or hide the tracker. Showing always puts it somewhere visible, and
-- says so in chat when there's no guide to show yet.
local function ToggleTracker()
    -- Arrow only: /ag shows or hides the arrow window instead.
    if AW.ArrowOnly and AW:ArrowOnly() then
        if AetherGuideDB then AetherGuideDB.hidden = not AetherGuideDB.hidden end
        AW:Sync()
        return
    end
    if frame:IsShown() and frame:GetNumPoints() > 0 then
        frame:Hide()
        if AetherGuideDB then AetherGuideDB.hidden = true end
        return
    end
    if frame:GetNumPoints() == 0 then
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -180)
    end
    if (frame:GetScale() or 0) < 0.5 then frame:SetScale(1) end
    if (frame:GetAlpha() or 0) < 0.2 then frame:SetAlpha(1) end
    frame:Show()
    if AetherGuideDB then AetherGuideDB.hidden = false end
    local _, _, guide = Engine:GetActiveStep()
    if not guide then
        print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["no guide is selected yet. Click the guide name at the top of the tracker to pick one."])
    end
end

-- Shared with feature files (Accessibility.lua, Keybinds.lua, Search.lua).
Engine.ToggleTracker = function() ToggleTracker() end
Engine.trackerParts = {
    frame = frame, navBox = navBox, arrow = arrowTex, distText = distText,
    actionText = actionText, noteText = noteText, objectiveText = objectiveText,
    utilityText = utilityText, selectorText = selectorText,
    drawer = drawerFrame, drawerRows = drawerRows,
    selector = selectorBtn, menu = menuFrame, menuRows = menuRows,
    prevButton = prevBtn, skipButton = skipBtn, stepsButton = stepsToggleBtn,
}

-- Minimap Button & Add-On Compartment
local minimapBtn = CreateFrame("Button", "AetherGuideMinimapButton", Minimap)
minimapBtn:SetSize(31, 31)
minimapBtn:SetFrameStrata("MEDIUM")
minimapBtn:SetFrameLevel(8)
minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
minimapBtn:RegisterForDrag("LeftButton")
minimapBtn:SetMovable(true)

local iconTex = minimapBtn:CreateTexture(nil, "BACKGROUND")
iconTex:SetSize(20, 20)
iconTex:SetPoint("CENTER", 0, 0)
iconTex:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\AetherGuideIcon")

local borderTex = minimapBtn:CreateTexture(nil, "OVERLAY")
borderTex:SetSize(52, 52)
borderTex:SetPoint("TOPLEFT", 0, 0)
borderTex:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

local highlightTex = minimapBtn:CreateTexture(nil, "HIGHLIGHT")
highlightTex:SetSize(22, 22)
highlightTex:SetPoint("CENTER", 0, 0)
highlightTex:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
highlightTex:SetBlendMode("ADD")

local function PositionMinimapButton(angleDeg)
    local angle = math.rad(angleDeg or 220)
    local radius = (Minimap:GetWidth() * 0.5) + 6
    local x = math.cos(angle) * radius
    local y = math.sin(angle) * radius
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

PositionMinimapButton(220)

local function UpdateMinimapDragAngle()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale() or 1
    cx, cy = cx / scale, cy / scale
    local deg = math.deg(math.atan2(cy - my, cx - mx))
    if deg < 0 then deg = deg + 360 end
    if AetherGuideDB then AetherGuideDB.minimapAngle = deg end
    PositionMinimapButton(deg)
end

minimapBtn:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", UpdateMinimapDragAngle) end)
minimapBtn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    UpdateMinimapDragAngle()
end)

Engine.OpenImport = function()
    importStatus:SetText("")
    RefreshSavedImportsList()
    importDialog:Show()
end
Engine.OpenSettings = function() OpenSettingsDialog() end
-- One part at a time, for /ag reset <part> (Windows.lua).
Engine.ResetTrackerLayout = function()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -180)
    AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 40, -180 }
    AetherGuideDB.size = nil
    ApplyCompactMode()
    frame:Show()
    AetherGuideDB.hidden = false
end
Engine.ResetMinimapButton = function()
    AetherGuideDB.minimapAngle = 220
    PositionMinimapButton(220)
    AetherGuideDB.showMinimap = true
    ApplyMinimapVisibility()
end

minimapBtn:SetScript("OnClick", function(self, button)
    if button == "LeftButton" then
        ToggleTracker()
    elseif button == "RightButton" then
        -- A menu of common actions (MinimapMenu.lua); importing is one of them.
        if Engine.MinimapMenu and Engine.MinimapMenu:Toggle(self) then return end
        Engine.OpenImport()
    end
end)

minimapBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(AetherGuide:ThemeText("Fantasy Glass: |cff66d9ffAetherGuide|r"))
    GameTooltip:AddLine(L["Left-Click: Toggle Tracker"], 0.9, 0.9, 0.9)
    GameTooltip:AddLine(Engine.MinimapMenu and L["Right-Click: Menu"] or L["Right-Click: Import Guide String"], 0.9, 0.9, 0.9)
    GameTooltip:AddLine(L["Drag: Move Button"], 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
minimapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

function AetherGuide_OnCompartmentClick(_, buttonName)
    if buttonName == "RightButton" then
        OpenSettingsDialog()
    else
        ToggleTracker()
    end
end

function AetherGuide_OnCompartmentEnter(_, button)
    GameTooltip:SetOwner(button or minimapBtn, "ANCHOR_LEFT")
    GameTooltip:AddLine(AetherGuide:ThemeText("Fantasy Glass: |cff66d9ffAetherGuide|r"))
    GameTooltip:AddLine(L["Left-Click: Toggle Tracker"], 0.9, 0.9, 0.9)
    GameTooltip:AddLine(L["Right-Click: Glass Theme Settings"], 0.9, 0.9, 0.9)
    GameTooltip:Show()
end

function AetherGuide_OnCompartmentLeave() GameTooltip:Hide() end

local ACTION_COLORS = {
    LEARN_PROFESSION=Engine:ColorText("TRAIN","[LEARN]"), TRAIN_RANK=Engine:ColorText("TRAIN","[RANK]"),
    SKILL_TARGET=Engine:ColorText("GRIND","[SKILL]"), GATHER_LOOP=Engine:ColorText("TRAVEL","[LOOP]"),
    GATHER=Engine:ColorText("BUY","[GATHER]"), CRAFT=Engine:ColorText("BUY","[CRAFT]"),
    LEARN_RECIPE=Engine:ColorText("TRAIN","[RECIPE]"), EVENT_WAIT=Engine:ColorText("TRAVEL","[EVENT]"), HANDIN=Engine:ColorText("TURNIN","[HAND IN]"),
    CHECKLIST = Engine:ColorText("TRAVEL","[CHECKLIST]"), ENCHANT = Engine:ColorText("TRAVEL","[ENCHANT]"),
    ACQUIRE = Engine:ColorText("BUY","[ACQUIRE]"), EQUIP = Engine:ColorText("BUY","[EQUIP]"),
    REPUTATION = Engine:ColorText("COMPLETE","[REPUTATION]"), ATTUNE = Engine:ColorText("COMPLETE","[ATTUNEMENT]"),
    INSTANCE = Engine:ColorText("TRAVEL","[INSTANCE]"), BOSS = Engine:ColorText("COMPLETE","[BOSS]"),
    ACCEPT = Engine:ColorText("ACCEPT","["..L["ACCEPT"].."]"),
    COMPLETE = Engine:ColorText("COMPLETE","["..L["COMPLETE"].."]"),
    TURNIN = Engine:ColorText("TURNIN","["..L["TURN IN"].."]"),
    TRAVEL = Engine:ColorText("TRAVEL","["..L["TRAVEL"].."]"),
    FLY = Engine:ColorText("FLY","["..L["FLIGHT PATH"].."]"),
    HEARTH = Engine:ColorText("HEARTH","["..L["HEARTH"].."]"),
    TRAIN = Engine:ColorText("TRAIN","["..L["TRAIN"].."]"),
    GRIND = Engine:ColorText("GRIND","["..L["LEVEL UP"].."]"),
    BUY = Engine:ColorText("BUY","["..L["BUY"].."]"),
}

-- Header text for steps that aren't about a quest.
local function GetStepHeadline(step)
    if step.title then return step.title end
    local a = step.action
    if a=="LEARN_PROFESSION" then return L["Learn %s"]:format(tostring(step.skillName))
    elseif a=="TRAIN_RANK" then return L["%s: train to the %s cap"]:format(tostring(step.skillName),tostring(step.skillCap))
    elseif a=="SKILL_TARGET" or a=="GATHER_LOOP" then return L["%s skill %s"]:format(tostring(step.skillName),tostring(step.skillTarget))
    elseif a=="LEARN_RECIPE" then return L["Learn recipe / confirm task"]
    elseif a=="EVENT_WAIT" then return L["Wait for event availability"]
    elseif a=="GATHER" or a=="CRAFT" then return (step.itemName or L["Item %s"]:format(tostring(step.itemId))).." × "..tostring(step.count or 1)
    elseif a == "GRIND" then
        return L["Reach level %s"]:format(tostring(step.level or "?"))
    elseif a == "TRAIN" then
        return L["Visit your class trainer"]
    elseif a == "FLY" then
        return L["Learn the flight path"]
    elseif a == "HEARTH" then
        return step.hearth == "SET" and L["Set your Hearthstone"] or L["Use your Hearthstone"]
    elseif a == "CHECKLIST" or a == "ENCHANT" or a == "BOSS" then
        return "Confirm task when complete"
    elseif a == "REPUTATION" then
        return "Reach your reputation target"
    elseif a == "ACQUIRE" or a == "EQUIP" then
        return step.itemName or ("Item "..tostring(step.itemId or "?"))
    elseif a == "BUY" then
        local util = Engine:GetStepUtilityInfo(step)
        return util and util.label or L["Buy supplies"]
    elseif a == "TRAVEL" then
        return L["Travel to the marked spot"]
    end
    return nil
end

-- A plain one-line description of a step, for other add-ons (Fantasy Glass UI's info bar).
local ActionTag
local ACTION_WORDS = { ACCEPT = L["Accept"], COMPLETE = L["Do"], TURNIN = L["Turn in"], TRAVEL = L["Go to"],
    FLY = L["Flight path"], HEARTH = L["Hearth"], TRAIN = L["Train"], GRIND = L["Level up"], BUY = L["Buy"],
    -- Pack steps (professions, writs, attunements and so on).
    HANDIN = L["Hand in"], CRAFT = L["Craft"], GATHER = L["Gather"], GATHER_LOOP = L["Gather"],
    LEARN_PROFESSION = L["Learn"], TRAIN_RANK = L["Train"], SKILL_TARGET = L["Skill"], LEARN_RECIPE = L["Recipe"],
    EVENT_WAIT = L["Event"], CHECKLIST = L["Checklist"], ENCHANT = L["Enchant"], ACQUIRE = L["Get"], EQUIP = L["Equip"],
    REPUTATION = L["Reputation"], ATTUNE = L["Attunement"], INSTANCE = L["Dungeon"], BOSS = L["Boss"] }
Engine.ACTION_WORDS = ACTION_WORDS -- the guide check (GuideQuality.lua) names steps the same way
function Engine:DescribeStep(step)
    if type(step) ~= "table" then return nil end
    local what = GetStepHeadline(step) or self:QuestTitle(step.questId)
        or (self.GetStepNote and self:GetStepNote(step) or step.note)
    local verb = ACTION_WORDS[step.action] or step.action or L["Step"]
    return what and (verb .. ": " .. what) or verb
end

-- The step's kind as a colored word ("Accept", "Turn in"), with the game's
-- quest marks for picking up and handing in.
-- (Icons.lua: the same marks everywhere; none with "Words instead of icons",
-- since the word follows anyway.)
local SEALS = { ACCEPT = "accept", TURNIN = "turnin" }
do
local ACTION_ROLE = { HANDIN = "TURNIN", CRAFT = "BUY", GATHER = "BUY", ACQUIRE = "BUY", EQUIP = "BUY",
    LEARN_PROFESSION = "TRAIN", TRAIN_RANK = "TRAIN", LEARN_RECIPE = "TRAIN", SKILL_TARGET = "GRIND",
    GATHER_LOOP = "TRAVEL", EVENT_WAIT = "TRAVEL", CHECKLIST = "TRAVEL", ENCHANT = "TRAVEL", INSTANCE = "TRAVEL",
    REPUTATION = "COMPLETE", ATTUNE = "COMPLETE", BOSS = "COMPLETE" }
SEALS.HANDIN = SEALS.TURNIN
ActionTag = function(action)
    local word = ACTION_WORDS[action]
    local tag = word and Engine:ColorText(ACTION_ROLE[action] or action, word)
        or (ACTION_COLORS[action] or tostring(action or "STEP")):gsub("[%[%]]", "")
    local seal = SEALS[action]
    seal = seal and not Engine.Icons:WordsOn() and Engine.Icons:Markup(seal) or ""
    return seal .. tag .. ":"
end
end

-- The pill: the step's title, its kind under it, and the quest mark.
local MARKS = { ACCEPT = "!", TURNIN = "?", HANDIN = "?", DONE = "*" }
function Engine.SetTrackerStep(title, kind, action)
    Engine.TrackerPill.title:SetText(title or "")
    actionText:SetText(kind or "")
    Engine.TrackerPill.mark.glyph:SetText(MARKS[action] or (action and ">" or "!"))
end

local function RefreshUI(guide, step, idx)
    if not guide then
        selectorText:SetText(L["Select a Guide..."])
        Engine.SetTrackerStep(L["Select a Guide..."], L["No active guide selected."], nil)
        Engine.trackerCount:SetText("")
        baseNote, shownNote = "", nil
        noteText:SetText("")
        utilityBadge:Hide()
        progressFill:SetWidth(1)
        UpdateNavigationIndicator()
        UpdateObjectiveProgress()
        RefreshStepDrawer()
        AW:Sync()
        Engine:RefreshTimeLeft()
        return
    end

    local done, total = Engine:GetApplicableProgress(guide)
    selectorText:SetText(guide.title or "")
    Engine.trackerCount:SetText(L["%d of %d"]:format(done, total))
    local pct = total > 0 and math.floor(done / total * 100 + 0.5) or 0
    local barMax = math.max(1, (progressBg:GetWidth() or 260))
    progressFill:SetWidth(math.max(1, barMax * (pct / 100)))

    if not step then
        Engine.SetTrackerStep(L["Route Complete"], guide.title or "", "DONE")
        baseNote, shownNote = L["All steps in this guide module are finished."], nil
        noteText:SetText(baseNote)
        utilityBadge:Hide()
        UpdateNavigationIndicator()
        UpdateObjectiveProgress()
        RefreshStepDrawer()
        AW:Sync()
        Engine:RefreshTimeLeft()
        return
    end

    local qTitle = GetStepHeadline(step) or Engine:QuestTitle(step.questId)
        or L["Quest #%s"]:format(tostring(step.questId or 0))
    Engine.SetTrackerStep(qTitle, (ActionTag(step.action):gsub(":$", "")), step.action)
    baseNote = (Engine.GetStepNote and Engine:GetStepNote(step, guide, idx) or step.note) or ""
    shownNote = nil
    UpdateWhere(step)

    local util = Engine:GetStepUtilityInfo(step)
    if util and not (AetherGuideDB and AetherGuideDB.compact) then
        utilityText:SetText((AetherGuide:ThemeText("|cffffd966[!] %s|r")):format(util.label))
        utilityBadge:Show()
    else
        utilityBadge:Hide()
    end

    UpdateNavigationIndicator()
    UpdateObjectiveProgress()
    RefreshStepDrawer()
    AW:Sync()
    Engine:RefreshTimeLeft()
end

-- Resizing: drag the grip in the bottom-right corner. The full tracker keeps
-- its width and height, compact mode keeps the width and sizes its own height.
local MIN_W, MAX_W, MIN_H, MAX_H = 380, 760, 170, 420
local DEFAULT_W, DEFAULT_H = 392, 200

local function SavedSize()
    local sz = AetherGuideDB and AetherGuideDB.size
    local w = type(sz) == "table" and tonumber(sz.w) or DEFAULT_W
    local h = type(sz) == "table" and tonumber(sz.h) or DEFAULT_H
    return math.max(MIN_W, math.min(MAX_W, w)), math.max(MIN_H, math.min(MAX_H, h))
end

frame:SetResizable(true)
local function SetSizeLimits(compact)
    local minH = compact and COMPACT_HEIGHT or MIN_H
    local maxH = compact and COMPACT_WITH_OBJECTIVES or MAX_H
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, minH, MAX_W, maxH)
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, minH)
        frame:SetMaxResize(MAX_W, maxH)
    end
end

local resizeGrip = CreateFrame("Button", nil, frame)
resizeGrip:SetSize(14, 14)
resizeGrip:SetPoint("BOTTOMRIGHT", -4, 4)
resizeGrip:SetFrameLevel(frame:GetFrameLevel() + 10)
resizeGrip:SetNormalTexture(Engine.Icons.Path("resize"))
resizeGrip:SetHighlightTexture(Engine.Icons.Path("resizeHi"))
resizeGrip:SetPushedTexture(Engine.Icons.Path("resizeDown"))
resizeGrip:SetScript("OnMouseDown", function()
    if AetherGuideDB and AetherGuideDB.locked then return end
    if InCombatLockdown and InCombatLockdown() then return end
    frame:StartSizing("BOTTOMRIGHT")
end)
resizeGrip:SetScript("OnMouseUp", function()
    frame:StopMovingOrSizing()
    if AetherGuideDB then
        local w, h = SavedSize()
        w = math.floor((frame:GetWidth() or w) + 0.5)
        if not AetherGuideDB.compact then h = math.floor((frame:GetHeight() or h) + 0.5) end
        AetherGuideDB.size = { w = w, h = h }
        -- Sizing can re-anchor the frame; keep its saved position in step.
        local point, _, relPoint, x, y = frame:GetPoint(1)
        AetherGuideDB.point = { point, "UIParent", relPoint, x, y }
    end
    if ApplyCompactMode then ApplyCompactMode() end
end)
resizeGrip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Drag to resize"])
    GameTooltip:Show()
end)
resizeGrip:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Keep the progress bar's fill in proportion while the width changes.
frame:HookScript("OnSizeChanged", function()
    local guide = Engine:GetActiveGuide()
    if not guide then return end
    local pct = Engine:GetGuideProgressPercent(guide)
    local barMax = math.max(1, (progressBg:GetWidth() or 260))
    progressFill:SetWidth(math.max(1, barMax * (pct / 100)))
end)

-- Where things sit (3.6.3): the pill on top always has the step, minimize,
-- the gear and Next. The full tracker adds the rounded card under it; compact
-- mode is the pill alone. Point at the pill in compact mode to see the note.
local function LayoutMode(compact)
    local cardParts = { selectorBtn, progressBg, progressFill, Engine.trackerCount, resizeGrip }
    Engine.ShowRoundGlass(frame, not compact)
    frame:EnableMouse(not compact)
    for _, part in ipairs(cardParts) do
        if compact then part:Hide() else part:Show() end
    end
    headerBand:Hide(); headerLine:Hide(); topSheen:Hide()
end

-- Compact mode: the note and objectives in a tooltip when you point at the pill.
pill:SetScript("OnEnter", function(self)
    if not (AetherGuideDB and AetherGuideDB.compact) then return end
    local step = Engine:GetActiveStep()
    if not step then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(pill.title:GetText() or "", 1, 1, 1, 1, true)
    local kind = actionText:GetText()
    if kind and kind ~= "" then GameTooltip:AddLine(kind, 1, 1, 1, true) end
    local note = noteText:GetText()
    if note and note ~= "" then GameTooltip:AddLine(note, 0.92, 0.95, 1, true) end
    local obj = BuildObjectiveSummary(step)
    if obj ~= "" then GameTooltip:AddLine(obj, 1, 1, 1, true) end
    GameTooltip:Show()
end)
pill:SetScript("OnLeave", function() GameTooltip:Hide() end)

ApplyCompactMode = function()
    local isCompact = AetherGuideDB and AetherGuideDB.compact
    LayoutMode(isCompact)
    if isCompact then
        compactBtn.icon:SetTexture(Engine.Icons.Path("expand"))
        SetSizeLimits(true)
        frame:SetSize((SavedSize()), COMPACT_HEIGHT)
        noteText:Hide()
        utilityBadge:Hide()
        skipBtn:Hide()
        stepsToggleBtn:Hide()
        pinBtn:Hide()
        prevBtn:Hide()
        nextBtn:Show()
        drawerFrame:Hide()
        UpdateObjectiveProgress()
    else
        compactBtn.icon:SetTexture(Engine.Icons.Path("collapse"))
        SetSizeLimits(false)
        frame:SetSize(SavedSize())
        noteText:Show()
        skipBtn:Show()
        stepsToggleBtn:Show()
        prevBtn:Show()
        nextBtn:Show()
        UpdateObjectiveProgress()
        local step = Engine:GetActiveStep()
        if Engine:GetStepUtilityInfo(step) then utilityBadge:Show() end
        if AetherGuideDB and AetherGuideDB.showStepList then
            drawerFrame:Show()
            RefreshStepDrawer()
        end
    end
    local guide = Engine:GetActiveGuide()
    if guide then
        local pct = Engine:GetGuideProgressPercent(guide)
        progressFill:SetWidth(math.max(1, (progressBg:GetWidth() or 260) * (pct / 100)))
    end
end

Engine.ApplyCompactMode = function() ApplyCompactMode() end -- for tests and features

compactBtn:SetScript("OnClick", function()
    if AetherGuideDB then AetherGuideDB.compact = not AetherGuideDB.compact end
    ApplyCompactMode()
end)
compactBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(AetherGuideDB and AetherGuideDB.compact and L["Show the full tracker"] or L["Make the tracker smaller"])
    GameTooltip:Show()
end)
compactBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function RestorePosition()
    ApplyLiveGlassTheme()
    AW:Restore()
    frame:ClearAllPoints()
    local p = AetherGuideDB and AetherGuideDB.point
    if type(p) == "table" and #p == 5 then
        frame:SetPoint(p[1], p[2], p[3], p[4], p[5])
    else
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -180)
    end
    if AetherGuideDB and AetherGuideDB.hidden then
        frame:Hide()
    end
    ApplyCompactMode()

    local angle = (AetherGuideDB and AetherGuideDB.minimapAngle) or 220
    PositionMinimapButton(angle)
    ApplyMinimapVisibility()
end

-- Zone Auto-Suggestion Banner
local zoneBanner = CreateFrame("Frame", "AetherGuideZoneBanner", frame, "BackdropTemplate")
zoneBanner:SetHeight(28)
zoneBanner:SetPoint("BOTTOMLEFT", pill, "TOPLEFT", 0, 4) -- above the pill (3.6.3)
zoneBanner:SetPoint("BOTTOMRIGHT", pill, "TOPRIGHT", 0, 4)
ApplyGlassStyle(zoneBanner, 0.88)
Engine.RoundGlass(zoneBanner, 10)
zoneBanner:Hide()

local zoneBannerText = zoneBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
zoneBannerText:SetPoint("LEFT", 8, 0)
zoneBannerText:SetPoint("RIGHT", -96, 0)
zoneBannerText:SetJustifyH("LEFT")
zoneBannerText:SetWordWrap(false)

local pendingSuggestedGuide = nil
local zoneLoadBtn = CreateGlassButton(zoneBanner, 48, 20, L["Switch"])
zoneLoadBtn:SetPoint("RIGHT", -44, 0)
zoneLoadBtn:SetScript("OnClick", function()
    if pendingSuggestedGuide then Engine:SelectGuide(pendingSuggestedGuide.id) end
    zoneBanner:Hide()
end)

local zoneDismissBtn = CreateGlassButton(zoneBanner, 34, 20, L["Hide"])
zoneDismissBtn:SetPoint("RIGHT", -6, 0)
zoneDismissBtn:SetScript("OnClick", function()
    if pendingSuggestedGuide and AetherGuideCharDB then
        AetherGuideCharDB.dismissedZonePrompts = AetherGuideCharDB.dismissedZonePrompts or {}
        AetherGuideCharDB.dismissedZonePrompts[pendingSuggestedGuide.id] = true
    end
    zoneBanner:Hide()
end)

Engine:RegisterCallback("ZONE_GUIDE_SUGGESTED", function(guide)
    pendingSuggestedGuide = guide
    zoneBannerText:SetText((AetherGuide:ThemeText("|cff66d9ff%s|r %s")):format(L["Zone Route:"], guide.title))
    zoneBanner:Show()
end)

-- Slash Commands: /ag & /aetherguide
SLASH_AETHERGUIDE1 = "/ag"
SLASH_AETHERGUIDE2 = "/aetherguide"
SlashCmdList["AETHERGUIDE"] = function(msg)
    local raw = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local lower = raw:lower()

    if lower == "import" then
        importStatus:SetText("")
        RefreshSavedImportsList()
        importDialog:Show()
    elseif lower == "export" then
        OpenExportForActiveGuide()
    elseif lower == "config" or lower == "settings" then
        OpenSettingsDialog()
    elseif lower == "rewards" then
        AetherGuideDB.autoPickReward = AetherGuideDB.autoPickReward == false
        print(L["AetherGuide auto-pick quest rewards:"], OnOff(AetherGuideDB.autoPickReward))
    elseif lower == "smart" then
        AetherGuideDB.smartOrder = AetherGuideDB.smartOrder == false
        print(L["AetherGuide smart order (closest task first):"], AetherGuideDB.smartOrder and OnOff(true) or (AetherGuide:ThemeText("|cffff5555") .. L["OFF, step by step"] .. "|r"))
        Engine:EvaluateProgress()
    elseif lower == "travel" or lower == "travel on" or lower == "travel off" then
        if lower ~= "travel" then
            AetherGuideDB.smartTravel = lower == "travel on"
            if Engine.ResetTravelHint then Engine:ResetTravelHint() end
            SyncAllSettingsStates()
        end
        local T = Engine.Travel
        print(AetherGuide:ThemeText("|cff66d9ff") .. L["AetherGuide smart travel:"] .. "|r", AetherGuideDB.smartTravel == false and (OnOff(false) .. " (/ag travel on)") or (OnOff(true) .. " (/ag travel off)"))
        if T then
            local known = #T:KnownTaxi()
            print("  " .. L["Flight paths known: %d%s"]:format(known, known == 0 and L[" (open any flight master's map so AetherGuide can see them)"] or ""))
            local hs = T:HearthSpot()
            print("  " .. L["Hearthstone:"] .. " " .. (hs and (T.ShortName(hs.name or "set") .. (T:HearthReady() and L[", ready"] or L[", on cooldown"])) or L["unknown (bind it at an innkeeper)"]))
            local step = Engine:GetActiveStep()
            local mapId, nx, ny = Engine:GetStepPoint(step)
            local goal, me = mapId and T.ToWorld(mapId, nx, ny), T:PlayerWorld()
            if Engine:IsHardcoreProfile() and Engine.HardcoreTravel then
                local hint=Engine:GetTravelHint(step); if hint then print("  "..hint.text) end
            elseif goal and me and AetherGuideDB.smartTravel ~= false then
                for _, line in ipairs(T:Describe(T:Plan(me, goal, T:Context()))) do print("  " .. line) end
            end
        end
    elseif lower == "gear" then
        AetherGuideDB.gearAdvisor = AetherGuideDB.gearAdvisor == false
        SyncAllSettingsStates()
        print(AetherGuide:ThemeText("|cff66d9ff") .. L["AetherGuide gear advisor:"] .. "|r", OnOff(AetherGuideDB.gearAdvisor))
    elseif lower == "gear reset" then
        if AetherGuideCharDB then AetherGuideCharDB.gearDismissed = {} end
        print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["items you turned down will be offered again."])
        if Engine.Gear then Engine.Gear:Check() end
    elseif lower == "skip" then
        Engine:SkipStep()
    elseif lower == "fgui" then
        Engine:ToggleFantasyGlassMatch()
    elseif lower == "unskip" then
        if not Engine:UnskipStep() then
            print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["nothing to bring back. To return to an older skipped step, use the Back button or pick it in the step list."])
        end
    elseif lower == "discord" then
        -- WoW can't open links, so show it selected, ready to copy.
        inspectorDialog:Show()
        inspectorTitle:SetText(AetherGuide:ThemeText("|cff66d9ff") .. L["AetherGuide on Discord"] .. "|r  " .. L["(Ctrl+C to copy)"])
        inspectorBox:SetText(Engine.DISCORD or "")
        inspectorBox:SetFocus()
        inspectorBox:HighlightText()
    elseif lower == "bug" then
        OpenBugReport()
    elseif lower == "minimap" then
        AetherGuideDB.showMinimap = AetherGuideDB.showMinimap == false
        ApplyMinimapVisibility()
        print(L["AetherGuide minimap button:"], AetherGuideDB.showMinimap and (AetherGuide:ThemeText("|cff66ff99") .. L["shown"] .. "|r") or (AetherGuide:ThemeText("|cffff5555") .. L["hidden"] .. "|r " .. L["(open AetherGuide from the add-on compartment or type /ag)"]))
    elseif lower == "lock" then
        if AetherGuideDB then AetherGuideDB.locked = not (AetherGuideDB.locked == true) end
        SyncAllSettingsStates()
        print(L["AetherGuide frame lock:"], (AetherGuideDB and AetherGuideDB.locked) and (AetherGuide:ThemeText("|cffffd966") .. L["LOCKED"] .. "|r") or (AetherGuide:ThemeText("|cff66ff99") .. L["UNLOCKED"] .. "|r"))
    elseif lower == "inspect" then
        OpenInspectorDialog(false)
    elseif lower == "validate" then
        OpenInspectorDialog(true)
    elseif lower == "auto" then
        AetherGuideDB.autoInteract = not AetherGuideDB.autoInteract
        SyncAllSettingsStates()
        print(L["AetherGuide takes and hands in route quests:"], AetherGuideDB.autoInteract
            and (OnOff(true) .. " " .. L["(hold Shift at a quest giver to do it yourself)"]) or OnOff(false))
    elseif lower:match("^rec%s+start") then
        local title = raw:match("^%S+%s+%S+%s*(.*)$")
        Engine.Recorder:Start(title)
    elseif lower:match("^rec%s+mark") then
        local note = raw:match("^%S+%s+%S+%s*(.*)$")
        Engine.Recorder:AddManualMark(note)
    elseif lower == "rec stop" then
        Engine.Recorder:Stop()
    elseif lower == "rec load" then
        Engine.Recorder:LoadIntoEngine()
    elseif lower:match("^reset%s+%S") and Engine.ResetPart then
        Engine.ResetPart(lower:match("^reset%s+(%S+)"))
    elseif lower == "reset" then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -180)
        AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 40, -180 }
        AetherGuideDB.minimapAngle = 220
        PositionMinimapButton(220)
        AetherGuideDB.size = nil
        AetherGuideDB.showMinimap = true
        ApplyMinimapVisibility()
        ApplyCompactMode()
        frame:Show()
        AetherGuideDB.hidden = false
    elseif lower == "" then
        ToggleTracker()
    elseif Engine.slashCommands[lower:match("^(%S+)") or ""] then
        local word, rest = raw:match("^(%S+)%s*(.*)$")
        local cmd = Engine.slashCommands[word:lower()]
        local ok, err = pcall(cmd.fn, rest or "", raw)
        if not ok then Engine:ReportError("/ag " .. word:lower(), err) end
    elseif lower == "help all" then
        -- Every feature command, one per line (route-author tools stay out).
        local extra = {}
        for word, cmd in pairs(Engine.slashCommands) do
            if not cmd.hidden then
                extra[#extra + 1] = "|cffffd966/ag " .. word .. "|r" .. (cmd.help and (": " .. L[cmd.help]) or "")
            end
        end
        table.sort(extra)
        print(L["AetherGuide commands:"])
        for _, line in ipairs(extra) do print("  " .. line) end
    else
        if Engine.SuggestCommand and Engine:SuggestCommand(raw) then return end
        print(L["AetherGuide commands:"] .. " /ag, /ag config, /ag import, /ag export, /ag skip, /ag unskip, /ag lock, /ag minimap, /ag fgui, /ag inspect, /ag validate, /ag bug, /ag discord, /ag auto, /ag rewards, /ag smart, /ag travel, /ag gear, /ag reset, /ag rec start [title], /ag rec mark [note], /ag rec stop, /ag rec load")
        print(L["Type /ag help all for every command."])
    end
end

Engine:RegisterCallback("ENGINE_READY", function()
    if Engine.FantasyGlassBeforePosition then pcall(Engine.FantasyGlassBeforePosition) end
    RestorePosition()
    local step, idx, guide = Engine:GetActiveStep()
    RefreshUI(guide, step, idx)
end)

local menuRefreshPending=false
local function QueueMenuRefresh()
    if not menuFrame:IsShown() or menuRefreshPending then return end
    if C_Timer and C_Timer.After then
        menuRefreshPending=true
        C_Timer.After(0.1,function() menuRefreshPending=false; if menuFrame:IsShown() then RebuildGuideMenu() end end)
    else RebuildGuideMenu() end
end
Engine:RegisterCallback("GUIDE_REGISTERED", QueueMenuRefresh)
Engine:RegisterCallback("GUIDE_UNREGISTERED", QueueMenuRefresh)
Engine:RegisterCallback("GUIDES_CHANGED", QueueMenuRefresh)

-- The game sends a quest's name after QuestTitle asks for it: show it.
do
    local watcher = CreateFrame("Frame")
    AetherGuide.SafeRegister(watcher, "QUEST_DATA_LOAD_RESULT")
    watcher:SetScript("OnEvent", function(_, _, questId, ok)
        if not ok then return end
        local step, idx, guide = Engine:GetActiveStep()
        if step and step.questId == questId then RefreshUI(guide, step, idx) end
    end)
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, step, idx)
    RefreshUI(guide, step, idx)
end)
-- Draw the tracker again for the step it's on (a look setting changed).
Engine.RedrawTracker = function()
    local step, idx, guide = Engine:GetActiveStep()
    if guide then RefreshUI(guide, step, idx) end
end

Engine:RegisterCallback("GUIDE_COMPLETED", function(guide)
    RefreshUI(guide, nil, #guide.steps + 1)
end)
