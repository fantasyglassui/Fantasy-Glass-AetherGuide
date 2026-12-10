-- AetherGuide/GroupBar.lua
-- A small row of buttons above the tracker for things you do with your group
-- or guild (4.5): send your step, ask the guild for help, a ready check
-- before an escort... Each feature adds its button with GroupBar:Add and
-- says when it can be used; the row only shows when at least one can.
-- Buttons only ever act when clicked.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GB = {}
Engine.GroupBar = GB

GB.defs = {}

Engine:RegisterSetting({
    key = "groupBar", section = "party",
    label = "Group buttons above the tracker",
    tooltip = "Show buttons above the tracker for things you can do with your group or guild, such as sending your step. They only show when they can be used.",
    default = true,
    onChange = function() GB:Refresh() end,
})

local function On() return Engine:GetSetting("groupBar") ~= false end

-- def = { id, label, width, order, shown = fn() -> bool, click = fn(), tooltip }
-- (label and tooltip may be functions, so they follow the language setting)
function GB.Text(v) if type(v) == "function" then return v() end return v end
function GB:Add(def)
    for i, d in ipairs(self.defs) do
        if d.id == def.id then self.defs[i] = def; return def end
    end
    self.defs[#self.defs + 1] = def
    table.sort(self.defs, function(a, b) return (a.order or 50) < (b.order or 50) end)
    return def
end

-- The buttons that can be used now, in order. Pure on the defs.
function GB:Visible()
    local out = {}
    if not On() then return out end
    for _, d in ipairs(self.defs) do
        local ok, yes = pcall(d.shown)
        if ok and yes then out[#out + 1] = d end
    end
    return out
end

local bar
local buttons = {}
local function Build()
    if bar or not CreateFrame or not UIParent then return bar end
    local tracker = _G.AetherGuideTrackerFrame
    if not tracker then return nil end
    bar = CreateFrame("Frame", "AetherGuideGroupBar", tracker)
    bar:SetHeight(24)
    bar:Hide()
    return bar
end

local function Button(i)
    if buttons[i] then return buttons[i] end
    local b = Engine.CreateGlassButton(bar, 90, 22, "")
    if Engine.RoundGlass then Engine.RoundGlass(b, "pill", true) end
    b:SetScript("OnClick", Engine:Guard("group bar", function(self)
        if self.def then self.def.click() end
        GB:Refresh()
    end))
    b:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.def and self.def.tooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(GB.Text(self.def.label), 1, 0.85, 0.42, 1, true)
        GameTooltip:AddLine(GB.Text(self.def.tooltip), 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buttons[i] = b
    return b
end

-- Above the party's "share quest" bar when it shows, else above the zone
-- banner, a tracker card or the tracker.
local function Place()
    local nudge = _G.AetherGuidePartyNudge
    local banner = _G.AetherGuideZoneBanner
    local card = _G.AetherGuideTrackerCard -- TrackerCards.lua's short cards
    local tracker = _G.AetherGuideTrackerFrame
    local above = (nudge and nudge:IsShown() and nudge) or (banner and banner:IsShown() and banner) or tracker
    if card and card:IsShown() and above == tracker then above = card end
    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", above, "TOPLEFT", 0, 4)
    bar:SetPoint("BOTTOMRIGHT", above, "TOPRIGHT", 0, 4)
end

function GB:Refresh()
    local list = self:Visible()
    if #list == 0 then
        if bar then bar:Hide() end
        return list
    end
    if not Build() then return list end
    local prev
    for i, d in ipairs(list) do
        local b = Button(i)
        b.def = d
        b:SetWidth(d.width or 90)
        local text = GB.Text(d.label)
        if b.label then b.label:SetText(text) elseif b.SetText then b:SetText(text) end
        b:ClearAllPoints()
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", bar, "LEFT", 0, 0) end
        b:Show()
        prev = b
    end
    for i = #list + 1, #buttons do buttons[i].def = nil; buttons[i]:Hide() end
    Place()
    bar:Show()
    return list
end

function GB:Frame() return bar end

-- Buttons from files that load before this one.
for _, def in ipairs(Engine.pendingGroupButtons or {}) do GB:Add(def) end
Engine.pendingGroupButtons = nil

Engine:RegisterNavigationTask("groupBar", 1, function() return On() or (bar ~= nil and bar:IsShown()) end,
    function() GB:Refresh() end)
Engine:RegisterCallback("STEP_CHANGED", function() GB:Refresh() end)
