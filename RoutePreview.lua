-- AetherGuide/RoutePreview.lua
-- Route preview links (4.0). When someone in your group or guild shares a
-- route (/ag share group), a link to it shows in your chat. Click it to see
-- the route first (levels, zones, quests and its steps) and add it from
-- there, or not. The "Add route?" question also gets a "Look first" button.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local RP = {}
Engine.RoutePreview = RP

RP.KEEP = 5
RP.received = {} -- { id, sender, text, guide }
local nextId = 0

local function Clean(s) return (tostring(s or ""):gsub("|", "/")) end

-- A link for chat.
function RP.Link(id, title)
    return ("|cff66d9ff|Haddon:AetherGuide:route:%d|h[%s]|h|r"):format(id, Clean(title))
end

-- A route arrived: keep it and put its link in chat. Returns the id.
function RP:Add(sender, text, guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
    nextId = nextId + 1
    table.insert(self.received, { id = nextId, sender = sender, text = text, guide = guide })
    while #self.received > self.KEEP do table.remove(self.received, 1) end
    G.Say(L["%s shared a route: %s. Click it to look before you add it."]:format(Clean(sender), RP.Link(nextId, guide.title or "?")))
    return nextId
end

function RP:Get(id)
    for _, r in ipairs(self.received) do if r.id == id then return r end end
end

-- A clicked link: true when it was ours.
function RP:HandleLink(link)
    local id = type(link) == "string" and tonumber(link:match("^addon:AetherGuide:route:(%d+)"))
    if not id then return false end
    if not self:Show(id) then G.Say(L["that shared route isn't here any more. Ask them to send it again."]) end
    return true
end

local function ZoneName(map)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or L["Map %d"]:format(map)
end

-- What the route is: lines for the window. Pure apart from map names.
function RP.Summary(guide, sender)
    local lines = {}
    local quests, zones, order = {}, {}, {}
    local nq = 0
    for _, s in ipairs(guide.steps) do
        if s.questId and s.questId > 0 and not quests[s.questId] then quests[s.questId] = true; nq = nq + 1 end
        local m = tonumber(s.zoneMapId)
        if m and m > 0 and not zones[m] then zones[m] = true; order[#order + 1] = m end
    end
    lines[#lines + 1] = Engine:ThemeText("|cffffd966") .. Clean(guide.title or "?") .. "|r"
    if sender then lines[#lines + 1] = L["From %s"]:format(Clean(sender)) end
    if guide.minLevel or guide.maxLevel then lines[#lines + 1] = L["Levels %s"]:format(("%s-%s"):format(guide.minLevel or "?", guide.maxLevel or "?")) end
    lines[#lines + 1] = L["%d steps, %d quests"]:format(#guide.steps, nq)
    local names = {}
    for i, m in ipairs(order) do if i <= 6 then names[#names + 1] = ZoneName(m) end end
    if #names > 0 then lines[#lines + 1] = L["Zones: %s"]:format(table.concat(names, ", ") .. (#order > 6 and ", ..." or "")) end
    lines[#lines + 1] = " "
    for i, s in ipairs(guide.steps) do
        local text = (Engine.DescribeStep and Engine:DescribeStep(s)) or Clean(s.note) or s.action
        lines[#lines + 1] = ("%d. %s"):format(i, Clean(text))
    end
    return lines
end

function RP:Show(id)
    local r = self:Get(id)
    if not r then return false end
    local w = G:ListWindow("AetherGuideRoutePreview", L["Shared route"], 1)
    if not w then return true end
    w:SetColumns({ RP.Summary(r.guide, r.sender) })
    w:SetButtons({
        { L["Add route"], function() RP:Accept(id); w:Hide() end },
        { L["Close"], function() w:Hide() end },
    })
    w:Show()
    return true
end

-- Add a previewed route (the same way as answering yes to the question).
function RP:Accept(id)
    local r = self:Get(id)
    local Editor = Engine.RouteEditor
    if not r or not Editor then return false end
    if StaticPopup_Hide then StaticPopup_Hide("AETHERGUIDE_ROUTE_OFFER") end
    Editor.offer = { sender = r.sender, text = r.text, guide = r.guide }
    return Editor:AcceptOffer()
end

-- Clicks on links: the game passes "addon:" links to EventRegistry (newer
-- clients); older ones only call SetItemRef.
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("SetItemRef", function(_, link) RP:HandleLink(link) end, RP)
elseif hooksecurefunc and SetItemRef then
    hooksecurefunc("SetItemRef", function(link) RP:HandleLink(link) end)
end
