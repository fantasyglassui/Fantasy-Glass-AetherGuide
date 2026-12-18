-- AetherGuide/ItemStarts.lua
-- Quests that start from an item or an object, marked on the world map.
--
-- Route data: an ACCEPT step whose quest starts from an item carries
--   item = <itemId>              (the item that starts the quest)
--   itemName = "Name"            (optional; otherwise the game's name is used)
-- and one that starts from something you click in the world (a wanted
-- poster, a book, a chest) carries
--   object = <objectId>          (optional; any true value works)
--   objectName = "Wanted Poster" (shown to the player)
-- The step's own zoneMapId/x/y say where to get the item or find the object.
--
-- The next such steps on the route (not yet taken or done) get a small gold
-- marker on the world map, beside the step's own mark, the same size on
-- screen however far the map is zoomed; its tooltip says what to look for.
-- The tracker says how the current one starts.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Ahead = Engine.RouteAhead
if not Ahead then return end

local ItemStarts = {}
Engine.ItemStarts = ItemStarts

ItemStarts.LOOK_AHEAD = 40   -- applicable steps to look through
ItemStarts.MAX_MARKERS = 8

Engine:RegisterSetting({
    key = "itemStartMarkers", section = "map",
    label = "Mark item and object quests",
    tooltip = "Marks quests on your route that start from an item or something you click (like a wanted poster) on the world map, with a label saying what to look for.",
    default = true,
    onChange = function() ItemStarts:RefreshWorldMap() end,
})

function ItemStarts:Enabled()
    return Engine:GetSetting("itemStartMarkers") ~= false
end

---------------------------------------------------------------------------
-- What starts a step's quest (no drawing; tested on its own)
---------------------------------------------------------------------------
local function ItemName(itemId)
    if not itemId then return nil end
    if C_Item and C_Item.GetItemNameByID then
        local ok, name = pcall(C_Item.GetItemNameByID, itemId)
        if ok and name then return name end
        -- Not cached yet: ask for it so the next redraw has the name.
        if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemId) end
    end
    return nil
end

local function InBags(itemId)
    if not itemId then return false end
    local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemId))
        or (GetItemCount and GetItemCount(itemId)) or 0
    return count > 0
end

-- nil, or { kind = "item"|"object", id, name, inBags, label, hint } for an
-- ACCEPT step that starts from an item or object.
function ItemStarts:Source(step)
    if type(step) ~= "table" or step.action ~= "ACCEPT" then return nil end
    if step.item then
        local id = tonumber(step.item)
        local name = step.itemName or ItemName(id)
        local bags = InBags(id)
        local label = L["Starts from an item"] .. (name and (": " .. name) or "")
        local hint
        if bags then
            hint = (L["You have %s. Use it from your bags to start the quest."]):format(name or L["the item"])
        else
            hint = (L["Get %s here, then use it from your bags to start the quest."]):format(name or L["the item"])
        end
        return { kind = "item", id = id, name = name, inBags = bags, label = label, hint = hint }
    end
    if step.object or step.objectName then
        local name = step.objectName
        return {
            kind = "object", id = tonumber(step.object), name = name,
            label = name and (L["Starts from "] .. name) or L["Starts from something you click"],
            hint = name and (L["Click %s to start the quest."]):format(name)
                or L["Look for something to click here to start the quest."],
        }
    end
    return nil
end

local function Taken(questId)
    if not questId or not C_QuestLog then return false end
    if C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questId) then return true end
    if C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questId) then return true end
    return false
end

-- The next item and object starts on the route: { idx, step, source }.
function ItemStarts:Upcoming()
    local guide = Engine:GetActiveGuide()
    local _, activeIdx = Engine:GetActiveStep()
    local out = {}
    if not guide or not activeIdx then return out end
    for _, idx in ipairs(Engine:GetUpcomingSteps(guide, activeIdx, self.LOOK_AHEAD)) do
        local step = guide.steps[idx]
        local source = self:Source(step)
        if source and not Taken(step.questId) then
            out[#out + 1] = { idx = idx, step = step, source = source }
            if #out >= self.MAX_MARKERS then break end
        end
    end
    return out
end

-- Markers for the map being viewed: { idx, step, source, x, y } in 0-1.
function ItemStarts:MapMarkers(viewedMap)
    local out = {}
    for _, entry in ipairs(self:Upcoming()) do
        local x, y = Ahead.StepOnMap(entry.step, viewedMap)
        if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            entry.x, entry.y = x, y
            out[#out + 1] = entry
        end
    end
    return out
end

-- In the tracker, under the current step.
Engine:RegisterNoteLine("itemStart", function(step)
    if not ItemStarts:Enabled() then return nil end
    local source = ItemStarts:Source(step)
    return source and (AetherGuide:ThemeText("|cffffd966") .. source.hint .. "|r") or nil
end, 15)

---------------------------------------------------------------------------
-- World map markers
---------------------------------------------------------------------------
local holder
local markers = {}

local function Canvas()
    if not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return nil end
    return WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
end

local function Ensure()
    if holder then return holder end
    local canvas = Canvas()
    if not canvas or not CreateFrame then return nil end
    holder = CreateFrame("Frame", "AetherGuideItemStartMarkers", canvas)
    holder:SetAllPoints(canvas)
    holder:SetFrameStrata("HIGH")
    -- Above the step pins (canvas level + 10) so the label stays readable.
    holder:SetFrameLevel((canvas:GetFrameLevel() or 0) + 12)
    return holder
end

local function MakeMarker(i)
    local m = CreateFrame("Button", nil, holder)
    m:SetSize(10, 10)
    local edge = m:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    Engine:Tint(edge, "SetColorTexture", "pinInterior", 0.95)
    if edge.SetRotation then edge:SetRotation(math.pi / 4) end
    local fill = m:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1.5, -1.5)
    fill:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    Engine:Tint(fill, "SetColorTexture", "itemGold", 1)
    if fill.SetRotation then fill:SetRotation(math.pi / 4) end
    m.fill = fill
    local mark = m:CreateFontString(nil, "OVERLAY")
    local font = (GameFontNormalSmall and GameFontNormalSmall.GetFont and GameFontNormalSmall:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    mark:SetFont(font, 7, "")
    mark:SetPoint("CENTER", 0, 0)
    mark:SetText(AetherGuide:ThemeText("|cff101820!|r"))
    -- What to look for: in the tooltip, and beside the marker only with
    -- "Step numbers on map marks" on, so the map stays clear.
    m.label = m:CreateFontString(nil, "OVERLAY")
    m.label:SetFont(font, 9, "OUTLINE")
    m.label:SetPoint("LEFT", m, "RIGHT", 2, 0)
    Engine:Tint(m.label, "SetTextColor", "itemText")
    m:SetScript("OnEnter", function(self)
        if not self.entry then return end
        local e = self.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.source.label, 1.0, 0.85, 0.4, true)
        local title = e.step.questId and C_QuestLog and C_QuestLog.GetTitleForQuestID
            and C_QuestLog.GetTitleForQuestID(e.step.questId)
        if title then GameTooltip:AddLine(L["Quest: "] .. title, 0.92, 0.95, 1.0, true) end
        GameTooltip:AddLine(e.source.hint, 0.92, 0.95, 1.0, true)
        if e.step.note then GameTooltip:AddLine(e.step.note, 0.75, 0.80, 0.90, true) end
        GameTooltip:AddLine(L["Click to jump to this step"], 0.6, 0.9, 0.7)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() GameTooltip:Hide() end)
    m:SetScript("OnClick", function(self)
        if self.entry then Engine:JumpToStep(self.entry.idx) end
    end)
    markers[i] = m
    return m
end

function ItemStarts:RefreshWorldMap()
    for _, m in ipairs(markers) do m:Hide() end
    if not self:Enabled() then return end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
    local viewedMap = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not viewedMap or not Ensure() then return end
    local w, h = holder:GetWidth(), holder:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local s = Engine.MapMarkScale and Engine.MapMarkScale() or 1
    local labels = Engine:GetSetting("mapPinNumbers") == true
    for i, entry in ipairs(self:MapMarkers(viewedMap)) do
        local m = markers[i] or MakeMarker(i)
        m.entry = entry
        m:SetScale(s)
        m:ClearAllPoints()
        -- Up and to the right of the step's own mark, so both can be seen.
        m:SetPoint("CENTER", holder, "TOPLEFT", entry.x * w / s + 8, -entry.y * h / s + 8)
        m.label:SetText(entry.source.label)
        m.label:SetShown(labels)
        m:Show()
    end
end

---------------------------------------------------------------------------
-- When to redraw
---------------------------------------------------------------------------
local hooked = false
local function HookWorldMap()
    if hooked or not WorldMapFrame then return end
    hooked = true
    WorldMapFrame:HookScript("OnShow", function() ItemStarts:RefreshWorldMap() end)
    if hooksecurefunc then
        if WorldMapFrame.SetMapID then
            hooksecurefunc(WorldMapFrame, "SetMapID", function() ItemStarts:RefreshWorldMap() end)
        end
        if WorldMapFrame.OnCanvasScaleChanged then
            hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() ItemStarts:RefreshWorldMap() end)
        end
        if WorldMapFrame.OnMapChanged then
            hooksecurefunc(WorldMapFrame, "OnMapChanged", function() ItemStarts:RefreshWorldMap() end)
        end
    end
end

Engine:RegisterCallback("ENGINE_READY", function()
    HookWorldMap()
    ItemStarts:RefreshWorldMap()
end)
Engine:RegisterCallback("STEP_CHANGED", function() ItemStarts:RefreshWorldMap() end)
-- Redrawn with the other map marks too (a map setting changed, say).
if Engine.AddMapLayer then
    Engine:AddMapLayer({ id = "itemStarts", show = function() ItemStarts:RefreshWorldMap() end })
end

-- Taking a quest removes its marker; an item's name can arrive a moment late.
local events = AetherGuide:EventFrame("ItemStarts")
AetherGuide.SafeRegister(events, "QUEST_ACCEPTED")
AetherGuide.SafeRegister(events, "GET_ITEM_INFO_RECEIVED")
AetherGuide.SafeRegister(events, "BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", Engine:Guard("item quest markers", function()
    ItemStarts:RefreshWorldMap()
end))
